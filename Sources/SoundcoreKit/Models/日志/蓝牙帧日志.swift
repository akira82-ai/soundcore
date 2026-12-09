import BeanKit
import Foundation

private func 是(_ 包: Packet, _ 回包: (type: UInt8, id: UInt8)) -> Bool {
    包.type == 回包.type && 包.id == 回包.id
}

extension 日志入口 {
    /// 记一个收到的帧。整帧十六进制都留着，只有三类不记内容：
    /// 密钥协商回包（2E 01，后半段是共享密钥）、文件头（1A 07，中间是加密的文件密钥）、音频切片（1A 08 / 1A 12）。
    public func 收包(_ 包: Packet) {
        let 类型编号 = String(format: "%02X %02X", 包.type, 包.id)
        let 状态 = String(format: "0x%02X", 包.status)
        if 是(包, Reply.keyExchange) {
            调试("← \(类型编号) 密钥协商回包，状态 \(状态)，长度 \(包.raw.count) 字节（内容不记）")
        } else if 是(包, Reply.fileHead) {
            记文件头(包, 类型编号: 类型编号, 状态: 状态)
        } else if 是(包, Reply.fileSlice) || 是(包, Reply.fileSliceAlt) {
            记切片(包, 类型编号: 类型编号, 状态: 状态)
        } else {
            调试("← \(包.raw.hex)")
        }
    }

    /// 记一个发出的帧，整帧十六进制都留着。只有开热点（1A 05）不记热点密码。
    public func 发包(_ 帧: Data) {
        let 字节 = Array(帧)
        guard 字节.count >= 7, 字节[5] == 0x1A, 字节[6] == 0x05 else {
            调试("→ \(字节.hex)")
            return
        }
        记开热点(字节)
    }

    private func 记文件头(_ 包: Packet, 类型编号: String, 状态: String) {
        // 认不出就不记内容：宁可少一行十六进制，也不能把密钥写进文件。
        guard let 头 = FileHead(packet: 包) else {
            调试("← \(类型编号) 文件头，状态 \(状态)，长度 \(包.raw.count) 字节，不足 97 字节（内容不记）")
            return
        }
        let 总字节 = 头.size == .max ? "未知" : String(头.size)
        // 整帧第 95 字节是结果码：0 正常，1 文件不存在，2 文件错误，3 已经传完。
        调试("← \(类型编号) 文件头，状态 \(状态)，fileId \(头.fileID)，传输总字节 \(总字节)，结果码 \(包.raw[95])，长度 \(包.raw.count) 字节（加密的文件密钥不记）")
    }

    private func 记切片(_ 包: Packet, 类型编号: String, 状态: String) {
        // 蓝牙一帧一片。Wi‑Fi 快传一帧里有二十来片，记首尾序号。
        let 片 = Slice.parse(包)
        let 序号: String
        if 片.count == 1 {
            序号 = "序号 \(片[0].sequence)"
        } else if let 首 = 片.first, let 末 = 片.last {
            序号 = "\(片.count) 片，序号 \(首.sequence)–\(末.sequence)"
        } else {
            序号 = "认不出单元"
        }
        调试("← \(类型编号) 切片，状态 \(状态)，\(序号)，长度 \(包.raw.count) 字节（音频不记）")
    }

    /// 载荷：热点名长度 u8 | 热点名 | 密码长度 u8 | 密码。
    private func 记开热点(_ 字节: [UInt8]) {
        let 载荷 = Array(字节.dropFirst(9))
        guard 载荷.count >= 2 else {
            调试("→ 1A 05 开热点，帧只有 \(字节.count) 字节（内容不记）")
            return
        }
        let 名长 = Int(载荷[0])
        guard 载荷.count >= 名长 + 2 else {
            调试("→ 1A 05 开热点，帧不完整，长度 \(字节.count) 字节（内容不记）")
            return
        }
        let 热点名 = String(decoding: 载荷[1..<(1 + 名长)], as: UTF8.self)
        let 密码长度 = Int(载荷[1 + 名长])
        调试("→ 1A 05 开热点，热点名 \(热点名)，密码 \(密码长度) 字节（密码不记）")
    }
}
