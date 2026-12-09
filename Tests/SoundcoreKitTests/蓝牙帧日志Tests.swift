import BeanKit
import Foundation
import Testing
@testable import SoundcoreKit

/// 造一个设备回包：09 FF 00 00 | 状态 | type | id | 长度 | 载荷 | 校验和
private func 回包(_ 类型: UInt8, _ 编号: UInt8, 状态: UInt8 = 1, _ 载荷: [UInt8] = []) -> Packet {
    let 总长 = 10 + 载荷.count
    var b: [UInt8] = [0x09, 0xFF, 0, 0, 状态, 类型, 编号, UInt8(总长 & 0xFF), UInt8(总长 >> 8)] + 载荷
    b.append(Frame.checksum(b[...]))
    return Packet(raw: b)
}

/// 让「蓝牙」这个入口记一个帧，返回文件里的最后一行。
private func 记下来的行(_ 房: 日志临时目录, _ 记: (日志入口) -> Void) throws -> String {
    记(房.日志器.取名("蓝牙"))
    return try 拆行(房.读()).last!
}

private func 小端(_ 值: UInt32) -> [UInt8] {
    [UInt8(值 & 0xFF), UInt8((值 >> 8) & 0xFF), UInt8((值 >> 16) & 0xFF), UInt8((值 >> 24) & 0xFF)]
}

/// 序号 u32 | 标志 | 160 字节音频密文 | 1 字节
private func 一片(_ 序号: UInt32, 标志: UInt8 = 0) -> [UInt8] {
    var 片: [UInt8] = 小端(序号)
    片 += [标志]
    片 += Array(repeating: 0xC3, count: 160)
    片 += [0]
    return 片
}

@Test func 普通回包整帧十六进制都留着() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 包 = 回包(0x01, 0x03, [5, 9])
    let 行 = try 记下来的行(房) { $0.收包(包) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] ← " + 包.raw.hex)
}

@Test func 密钥协商回包只记长度() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    var 载荷: [UInt8] = [0x04]                             // 设备公钥，65 字节
    载荷 += Array(repeating: 0x11, count: 64)
    载荷 += Array(repeating: 0xA5, count: 32)              // 共享密钥，32 字节
    let 行 = try 记下来的行(房) { $0.收包(回包(0x2E, 0x01, 载荷)) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] ← 2E 01 密钥协商回包，状态 0x01，长度 107 字节（内容不记）")
    #expect(!行.contains("A5") && !行.contains("11 11"))
}

@Test func 文件头回包不记加密的文件密钥() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    var 载荷: [UInt8] = [0xD4, 0x1F, 0xF5, 0x6A]           // fileId
    载荷 += [0x00, 0x78, 0x03, 0x00]                       // 传输总字节
    载荷 += Array(repeating: 0x0F, count: 16)              // 文件 nonce
    载荷 += Array(repeating: 0x5C, count: 46)              // 加密的文件密钥
    载荷 += Array(repeating: 0x5E, count: 16)              // 会话 nonce
    载荷 += [0]                                            // 结果码
    let 行 = try 记下来的行(房) { $0.收包(回包(0x1A, 0x07, 载荷)) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] ← 1A 07 文件头，状态 0x01，fileId 1794449364，传输总字节 227328，结果码 0，长度 97 字节（加密的文件密钥不记）")
    #expect(!行.contains("5C") && !行.contains("0F"))
}

@Test func 不足九十七字节的文件头不记内容() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 行 = try 记下来的行(房) { $0.收包(回包(0x1A, 0x07, [0xEE, 0xEE])) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] ← 1A 07 文件头，状态 0x01，长度 12 字节，不足 97 字节（内容不记）")
    #expect(!行.contains("EE"))
}

@Test func 切片回包不记音频() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 行 = try 记下来的行(房) { $0.收包(回包(0x1A, 0x08, 一片(12))) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] ← 1A 08 切片，状态 0x01，序号 12，长度 176 字节（音频不记）")
    #expect(!行.contains("C3"))
}

// Wi‑Fi 快传一帧里有二十来片，另一种编号 1A 12。
@Test func 一帧多片的切片记首尾序号() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 行 = try 记下来的行(房) { $0.收包(回包(0x1A, 0x12, 一片(0) + 一片(1, 标志: 1))) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] ← 1A 12 切片，状态 0x01，2 片，序号 0–1，长度 342 字节（音频不记）")
    #expect(!行.contains("C3"))
}

@Test func 发出的帧整帧十六进制都留着() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    var 公钥: [UInt8] = [0x04]
    公钥 += Array(repeating: 0x7B, count: 64)
    let 设备信息 = Command.deviceInfo()
    let 密钥协商 = Command.keyExchange(publicKey: Data(公钥))
    let 日志 = 房.日志器.取名("蓝牙")
    日志.发包(设备信息)
    日志.发包(密钥协商)
    let 行 = 拆行(try 房.读())
    // 密钥协商发出去的是自己的公钥，照记。
    #expect(行[1] == "2026-12-09 14:00:00 [调试] [蓝牙] → " + Array(设备信息).hex)
    #expect(行[2] == "2026-12-09 14:00:00 [调试] [蓝牙] → " + Array(密钥协商).hex)
    #expect(行[2].contains("2E 01") && 行[2].contains("7B"))
}

@Test func 开热点的帧不记热点密码() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 帧 = Command.wifiConfig(ssid: "WiFi-1799042004", password: "1799042004")
    let 行 = try 记下来的行(房) { $0.发包(帧) }
    #expect(行 == "2026-12-09 14:00:00 [调试] [蓝牙] → 1A 05 开热点，热点名 WiFi-1799042004，密码 10 字节（密码不记）")
    #expect(!行.contains("08 EE"))
}
