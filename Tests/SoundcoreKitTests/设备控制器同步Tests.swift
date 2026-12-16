import AVFoundation
@testable import BeanKit
import Foundation
import Testing
@testable import SoundcoreKit

private let 编号a: UInt32 = 1_794_449_364
private let 编号b: UInt32 = 1_794_449_500
private let 编号c: UInt32 = 1_794_449_200
private let 编号d: UInt32 = 1_794_449_100

/// 一页旧格式的清单回包（1A 0E）：条数 ｜ 每条 8 字节（编号、时长毫秒）｜ 当前文件。
private func 清单页旧格式(_ 文件们: [RemoteFile], 当前文件: UInt32 = 0) -> Packet {
    var 载荷: [UInt8] = le16(文件们.count)
    for 文件 in 文件们 {
        载荷 += le32(文件.id)
        载荷 += le32(文件.durationMs)
    }
    载荷 += le32(当前文件)
    return 造回包(0x1A, 0x0E, 载荷: 载荷)
}

/// 让录音库里已经有一条录音。
@MainActor private func 本机已有(_ 台: 设备测试台, _ 编号: UInt32, 时长: TimeInterval) async throws {
    try await 台.录音库.收下(下载好的录音(编号: 编号, 开始时间: nil, 时长: 时长, 标记: [], 音频: Data(真包.取(1)[0])))
}

@MainActor private func ogg文件(_ 台: 设备测试台, _ 编号: UInt32) -> URL { 台.录音目录.appendingPathComponent("\(编号).ogg") }

// MARK: - 清单

@Test @MainActor func 清单满一页就要下一页，最后合成一份() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 十条 = (0..<10).map { RemoteFile(id: UInt32(1_794_449_000 + $0), durationMs: 1000) }
        let 三条 = (10..<13).map { RemoteFile(id: UInt32(1_794_449_000 + $0), durationMs: 1000) }
        let 开着 = 三条[0].id
        await 台.握手到密钥协商()
        let 豆 = 假录音豆()
        try 豆.答密钥协商(蓝牙, 对: 蓝牙.最后发出()!)
        await 台.走(0.4)
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 1 }, 说明: "要清单第 0 页")

        蓝牙.喂(清单页(十条))
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "满页了，要第 1 页")
        #expect(蓝牙.最后发出() == Command.listFiles(page: 1))
        // 清单没回来之前界面上还是空的
        #expect(设备.正在列清单)
        #expect(设备.设备清单.isEmpty)

        // 设备也可能回旧格式的页，照样对得上 1B 0E 的请求
        蓝牙.喂(清单页旧格式(三条, 当前文件: 开着))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        #expect(设备.设备清单.count == 13)
        // 新的排前面
        #expect(设备.设备清单.first?.id == 三条[2].id)
        #expect(设备.设备清单.last?.id == 十条[0].id)
        #expect(设备.当前录音编号 == 开着)
        #expect(设备.录音状态 == .暂停中)
        #expect(台.有没有日志("清单：录音豆里 13 条，本机还没有 13 条"))
        // 同步从新的开始；开着的那条不下，正在下的是第二条新的
        #expect(设备.下载中?.编号 == 三条[2].id)     // 最新的那条
        #expect(设备.下载队列.count == 11)
    }
}

@Test @MainActor func 翻页没等到回包清单算不完整，不拿它判断不见了() async throws {
    let 十条 = (0..<10).map { RemoteFile(id: UInt32(1_794_449_000 + $0), durationMs: 1000) }
    var 台账 = 设备台账()
    // 上次除了这十条，还有一条现在不在清单里的
    台账.上次设备上的 = Set(十条.map(\.id))
    台账.上次设备上的.insert(99)
    try await 设备测试台.用(先放台账: 台账) { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        await 台.握手到密钥协商()
        let 豆 = 假录音豆()
        try 豆.答密钥协商(蓝牙, 对: 蓝牙.最后发出()!)
        await 台.走(0.4)
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 1 }, 说明: "要清单第 0 页")
        蓝牙.喂(清单页(十条))
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "要第 1 页")

        // 第 1 页设备一直不回
        await 台.走(7)
        await 几轮()
        #expect(设备.正在列清单)
        await 台.走(1)
        await 等到({ !设备.正在列清单 }, 说明: "超时后清单结束")
        #expect(设备.设备清单.count == 10)
        #expect(设备.不见的录音.isEmpty)
        #expect(台.读台账() == 台账)
        // 清单不完整就不开始同步
        #expect(设备.下载中 == nil)
        #expect(设备.下载队列.isEmpty)
        #expect(蓝牙.发出次数(0x1A, 0x07) == 0)
        #expect(台.有没有日志("清单（不完整）：录音豆里 10 条，本机还没有 10 条"))
        #expect(台.有没有日志("[错误] [设备控制器] 清单第 1 页 失败：清单第 1 页 等了 8 秒没有回包，耗时 8000 毫秒"))
    }
}

@Test @MainActor func 上次在录音豆里的录音不见了就报，本机删的不报，一次连接只报一次() async throws {
    var 台账 = 设备台账()
    台账.上次设备上的 = [编号a, 编号b, 编号c, 编号d]
    台账.本机删过的 = [编号b]
    try await 设备测试台.用(先放台账: 台账) { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        // d 以前下载过
        try await 本机已有(台, 编号d, 时长: 0.02)
        // 这次录音豆里一条都没有了
        _ = try await 台.连上并握手([])
        // b 是本机删的，不报。a、c 没下载过，d 下载过
        #expect(设备.不见的录音 == [编号d, 编号c, 编号a])
        #expect(设备.不见的里没下载过的 == 2)
        #expect(台.有没有日志("上次在录音豆里的 3 条不在了，不是本机删的（其中 2 条没下载过）：\(编号d) \(编号c) \(编号a)"))
        #expect(台.读台账().上次设备上的.isEmpty)
        // b 已经不在设备上，「本机删过的」里不用再记它
        #expect(台.读台账().本机删过的.isEmpty)

        // 这次连接里再列一次清单，不再报
        设备.刷新清单()
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "刷新清单")
        蓝牙.喂(清单页([]))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        #expect(台.日志行().filter { $0.contains("条不在了") }.count == 1)
        #expect(台.日志行().filter { $0.contains("用户：刷新清单") }.count == 1)
    }
}

@Test @MainActor func 上次的录音都还在就不报() async throws {
    var 台账 = 设备台账()
    台账.上次设备上的 = [编号a]
    try await 设备测试台.用(先放台账: 台账) { 台 in
        let 设备 = 台.设备
        _ = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 200)])
        #expect(设备.不见的录音.isEmpty)
        #expect(台.有没有日志("连上了，上次在录音豆里的录音都还在"))
    }
}

// MARK: - 下载

@Test @MainActor func 关闭自动同步保留当前下载，完成后重新打开才下载下一条() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([
            RemoteFile(id: 编号a, durationMs: 2000),
            RemoteFile(id: 编号b, durationMs: 2000)
        ])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始自动下载")
        #expect(设备.下载中?.编号 == 编号b)
        #expect(设备.下载队列 == [编号a])

        设备.设置自动同步(false)
        #expect(设备.下载中?.编号 == 编号b)
        #expect(设备.下载队列.isEmpty)
        let 文件 = 豆.文件(编号b, 秒: 2)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        await 几轮()
        for 序号 in 0..<100 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        await 等到({ 台.录音库.已下载的录音()[编号b] != nil }, 说明: "当前录音存好")
        #expect(设备.下载中 == nil)
        #expect(蓝牙.发出次数(0x1A, 0x07) == 1)

        设备.设置自动同步(true)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "恢复自动下载")
        #expect(设备.下载中?.编号 == 编号a)
    }
}

@Test @MainActor func 下载一条加密录音，解密后存成Ogg和WAV，标记从切片里来() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 2000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "自动下载 a")
        #expect(蓝牙.最后发出() == Command.pullFile(编号a))
        #expect(设备.下载中?.编号 == 编号a)
        #expect(设备.下载中?.预期 == 16_000)
        #expect(台.有没有日志("自动同步：设备上有 1 条本机没有"))
        #expect(台.有没有日志("开始下载 \(编号a)，约 2.0 秒的录音"))

        let 文件 = 豆.文件(编号a, 秒: 2, 标记: [30, 31, 150])     // 100 片
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        await 几轮()
        // 乱着发，重复发
        let 顺序 = (0..<100).filter { $0 % 2 == 0 } + (0..<100).filter { $0 % 2 == 1 } + [0, 50]
        for 序号 in 顺序 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        await 等到({ 台.录音库.已下载的录音()[编号a] != nil }, 说明: "a 存好")

        #expect(设备.下载中 == nil)
        #expect(设备.设备清单.first?.已下载 == true)
        #expect(abs((台.录音库.已下载的录音()[编号a] ?? 0) - 2.0) < 1e-9)
        // 设备上第 30、31 片按过标记键，挨着算一个（0.6 秒）；第 150 片超出这条录音，不算
        #expect(差不多(台.录音库.找条目(编号a)?.标记 ?? [], [0.6]))

        // Ogg 和解密出来的音频逐字节一样；WAV 是 16 千赫
        let ogg = try Data(contentsOf: ogg文件(台, 编号a))
        #expect(ogg == OggOpus.mux(packets: 真包.取(100)))
        let wav = try AVAudioFile(forReading: 台.录音目录.appendingPathComponent("\(编号a).wav"))
        #expect(wav.fileFormat.sampleRate == 16_000)
        #expect(abs(Double(wav.length) / 16_000 - 2.0) < 0.1)

        #expect(日志里缺的(台, 要含有的: [
            "调用 存入录音库 \(编号a)", "存入录音库 \(编号a) 成功，耗时",
            "下载结束：\(编号a)，100 个切片包，收到 16000 / 16000 字节",     // 第 100 片到齐就传完了，后两片是重复的
            "\(编号a) 已存好：2.0 秒，1 个重点标记",
        ]) == [])
        // 103 个切片包里，第 1 包和第 100 包按进度记；传完之后又来的两片（重复的 0 和 50）没有下载任务认领，各记一行
        let 切片行 = 台.日志行().filter { $0.contains("← 1A 08 切片") }
        try #require(切片行.count == 4)
        #expect(切片行[0].contains("序号 0，"))
        #expect(切片行[1].contains("序号 99，"))
        #expect(切片行[2].contains("序号 0，"))
        #expect(切片行[3].contains("序号 50，"))

        // 日志里搜不到密钥，也搜不到音频
        let 文本 = 台.日志文本()
        #expect(!文本.contains("soundcored3200"))
        for 机密 in [豆.会话密钥, 豆.共享密钥, 文件.文件密钥, 文件.开头几片的密文] {
            #expect(!文本.contains(机密.prefix(4).hex))
        }
        for 片 in 真包.取(100) {
            #expect(!文本.contains(片.prefix(4).hex))
        }
    }
}

@Test @MainActor func 不是这一条的文件头不管它() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 2000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载 a")
        let 文件 = 豆.文件(编号a, 秒: 2)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        await 几轮()
        #expect(设备.下载中?.预期 == 16_000)

        // 上一次没取消干净的别条录音（1 秒，8000 字节），文件头这时才到
        蓝牙.喂(豆.文件(编号b, 秒: 1).文件头包(会话密钥: 豆.会话密钥))
        await 几轮()
        #expect(设备.下载中?.编号 == 编号a)
        #expect(设备.下载中?.预期 == 16_000)
        #expect(设备.最近的问题 == nil)

        // a 照常传完，存下来的就是 a
        for 序号 in 0..<100 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        await 等到({ 台.录音库.已下载的录音()[编号a] != nil }, 说明: "a 存好")
        let 条 = try #require(台.录音库.找条目(编号a))
        #expect(abs(条.时长 - 2.0) < 1e-9)
        try #expect(Data(contentsOf: ogg文件(台, 编号a)) == OggOpus.mux(packets: 真包.取(100)))
        #expect(台.录音库.条目数 == 1)
    }
}

@Test @MainActor func 设备提前说传完就从断点续传，中间丢的片留空() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])     // 50 片
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 文件 = 豆.文件(编号a, 秒: 1)

        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        for 序号 in 0..<20 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        // 中途暂停过的录音，设备传到一段的结尾就报「传完」
        蓝牙.喂(造回包(0x1A, 0x0A))
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "第一次续传")
        // 断点按每片 166 字节算
        #expect(蓝牙.最后发出() == Command.pullFile(编号a, offset: 20 * 166))
        #expect(台.有没有日志("\(编号a) 还没传全（3200 / 8000 字节），第 1 次续传"))

        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        for 序号 in 20..<45 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        蓝牙.喂(造回包(0x1A, 0x0A))
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 3 }, 说明: "第二次续传")
        #expect(蓝牙.最后发出() == Command.pullFile(编号a, offset: 45 * 166))
        #expect(台.有没有日志("第 2 次续传"))

        // 最后一段漏了一片（46）：那一处留空，其余照旧
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        for 序号 in [45, 47, 48, 49] { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        await 等到({ 台.录音库.已下载的录音()[编号a] != nil }, 说明: "存好")
        #expect(蓝牙.发出次数(0x1A, 0x07) == 3)
        let 该有的 = 真包.取(50).enumerated().map { $0.offset == 46 ? Data(count: 160) : $0.element }
        let 存下的 = try Data(contentsOf: ogg文件(台, 编号a))

        #expect(存下的 == OggOpus.mux(packets: 该有的))
    }
}

@Test @MainActor func 续传也没有新数据就不下了，报没传完整() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 文件 = 豆.文件(编号a, 秒: 1)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        for 序号 in 0..<20 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        蓝牙.喂(造回包(0x1A, 0x0A))
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "续传一次")

        // 续传回来一个头，还是一片都没有，设备又报传完
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        蓝牙.喂(造回包(0x1A, 0x0A))
        await 等到({ 设备.最近的问题 != nil }, 说明: "判没传完整")
        #expect(蓝牙.发出次数(0x1A, 0x07) == 2)
        #expect(设备.最近的问题 == .没下载下来(编号: 编号a, 原因: "没传完整，只收到 40%"))
        // 录音还在录音豆里，本机一个文件都不留
        #expect(台.录音库.已下载的录音().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: ogg文件(台, 编号a).path))
        #expect(设备.设备清单.first?.已下载 == false)
        #expect(台.有没有日志("[错误] [设备控制器] \(编号a) 没下载下来：没传完整，只收到 40%。录音还在录音豆里"))
    }
}

@Test @MainActor func 只回文件头不给数据，五秒再要一次，二十秒判失败() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 头 = 豆.文件(编号a, 秒: 1).文件头包(会话密钥: 豆.会话密钥)
        蓝牙.喂(头)
        for _ in 0..<5 {
            await 台.走(1)
            await 几轮()
        }
        #expect(蓝牙.发出次数(0x1A, 0x07) == 1)
        await 台.走(1)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "五秒没数据，再要一次")
        #expect(台.有没有日志("\(编号a) 没等到数据，再要一次"))

        蓝牙.喂(头)
        for _ in 0..<20 {
            await 台.走(1)
            await 几轮()
        }
        #expect(设备.最近的问题 == nil)
        await 台.走(1)
        await 等到({ 设备.最近的问题 != nil }, 说明: "二十秒判失败")
        #expect(设备.最近的问题 == .没下载下来(编号: 编号a, 原因: "20 秒里设备没有回传数据"))
        // 只再要过一次，没有没完没了地要
        #expect(蓝牙.发出次数(0x1A, 0x07) == 2)
    }
}

@Test @MainActor func 要了文件连文件头都不回，超时就算这条没下下来() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        _ = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        await 台.走(9)
        await 几轮()
        #expect(设备.最近的问题 == nil)
        await 台.走(1)
        await 等到({ 设备.最近的问题 != nil }, 说明: "十秒超时")
        #expect(设备.最近的问题 == .没下载下来(编号: 编号a, 原因: "要文件 \(编号a) 等了 10 秒没有回包"))
        #expect(台.有没有日志("[错误] [设备控制器] 要文件 \(编号a) 失败："))
    }
}

@Test @MainActor func 传到一半停了，三秒没新数据按传完处理() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 文件 = 豆.文件(编号a, 秒: 1)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        for 序号 in 0..<30 { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        for _ in 0..<3 {
            await 台.走(1)
            await 几轮()
        }
        #expect(设备.最近的问题 == nil)
        await 台.走(1)
        await 等到({ 设备.最近的问题 != nil }, 说明: "三秒后按传完处理")
        #expect(台.有没有日志("\(编号a) 3 秒没有新数据，按传完处理"))
        #expect(设备.最近的问题 == .没下载下来(编号: 编号a, 原因: "没传完整，只收到 60%"))
    }
}

@Test @MainActor func 文件头的结果码不是零就不下() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        蓝牙.喂(豆.文件(编号a, 秒: 1).文件头包(会话密钥: 豆.会话密钥, 结果码: 1))
        await 等到({ 设备.最近的问题 != nil }, 说明: "结果码不是零")
        #expect(设备.最近的问题 == .没下载下来(编号: 编号a, 原因: "文件头的结果码是 1（1 文件不存在，2 文件错误，3 已经传完）"))
    }
}

@Test @MainActor func 设备一个片都没给就报传完，算这条是空的() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 200)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 文件 = 豆.文件(编号a, 秒: 0)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        蓝牙.喂(造回包(0x1A, 0x0A))
        await 等到({ 设备.最近的问题 != nil }, 说明: "空的")
        #expect(设备.最近的问题 == .没下载下来(编号: 编号a, 原因: "这条录音是空的"))
    }
}

@Test @MainActor func 正在录音的时候不开始下一条，录完了接着下() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号b, durationMs: 200), RemoteFile(id: 编号a, durationMs: 200)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下 b")
        #expect(设备.下载中?.编号 == 编号b)

        // b 传完。隔的那一秒半里，录音豆上有人按了开始
        await 台.传一条(豆.文件(编号b, 秒: 0.2), 豆: 豆)
        蓝牙.喂(录音控制回包(1))
        await 台.走(1.5)
        await 几轮()
        #expect(设备.录音状态 == .录音中)
        #expect(蓝牙.发出次数(0x1A, 0x07) == 1)
        #expect(设备.下载队列 == [编号a])
        #expect(台.有没有日志("正在录音，排着的 1 条等录完再下"))

        // 录完了，清单回来：排着的 a 接着下，刚录的 c 排在后面
        蓝牙.喂(录音控制回包(0))
        await 台.走(1.5)
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "录完重列清单")
        蓝牙.喂(清单页([RemoteFile(id: 编号c, durationMs: 300), RemoteFile(id: 编号b, durationMs: 200),
                        RemoteFile(id: 编号a, durationMs: 200)]))
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "接着下 a")
        #expect(蓝牙.最后发出() == Command.pullFile(编号a))
        #expect(设备.下载队列 == [编号c])

        await 台.传一条(豆.文件(编号a, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.条目数 == 2 }, 说明: "a 存好")
        await 台.走(1.5)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 3 }, 说明: "再下 c")
        await 台.传一条(豆.文件(编号c, 秒: 0.3), 豆: 豆)
        await 等到({ 台.录音库.条目数 == 3 }, 说明: "三条都存好")
        #expect(设备.最近的问题 == nil)
    }
}

@Test @MainActor func 下载到一半录音豆开始录音，传输停下不算失败，录完重新下() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 1000)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 文件 = 豆.文件(编号a, 秒: 1)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        for 序号 in 0..<20 { 蓝牙.喂(文件.切片包(UInt32(序号))) }

        // 真机上录音一开始，设备就不再传了
        蓝牙.喂(录音控制回包(1))
        for _ in 0..<4 { await 台.走(1) }
        await 等到({ 设备.下载中 == nil }, 说明: "收起这条")
        #expect(设备.最近的问题 == nil)
        #expect(台.有没有日志("\(编号a) 录音时设备不传了，只收到 40%，等录完再下"))
        #expect(台.日志行().filter { $0.contains("没下载下来") }.isEmpty)
        #expect(设备.下载队列 == [编号a])

        // 录完了：排回队首的这条马上重新下，下完存好
        蓝牙.喂(录音控制回包(0))
        await 台.走(1.5)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "重新下")
        #expect(蓝牙.最后发出() == Command.pullFile(编号a))
        await 台.传一条(文件, 豆: 豆)
        await 等到({ 台.录音库.已下载的录音()[编号a] != nil }, 说明: "a 存好")
        // 录完该列的那次清单没丢：下载的时候不列，下载完了补上
        await 台.走(1.5)
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "下载完补上清单")
        蓝牙.喂(清单页([RemoteFile(id: 编号a, durationMs: 1000)]))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        #expect(设备.设备清单.first?.已下载 == true)
        #expect(设备.最近的问题 == nil)
    }
}

@Test @MainActor func 这条的问题解决了，就把报着它的问题撤掉() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 200)])

        // 没下载下来；再点下载成了，那句撤掉
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        蓝牙.喂(豆.文件(编号a, 秒: 0.2).文件头包(会话密钥: 豆.会话密钥, 结果码: 1))
        await 等到({ 设备.最近的问题 != nil }, 说明: "报没下载下来")
        设备.下载(编号a)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "再下")
        await 台.传一条(豆.文件(编号a, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.已下载的录音()[编号a] != nil }, 说明: "a 存好")
        #expect(设备.最近的问题 == nil)

        // 删除被拒；再删成了，那句撤掉
        设备.从录音豆删除(编号a)
        await 等到({ 蓝牙.发出次数(0x1A, 0x10) == 1 }, 说明: "发删除")
        蓝牙.喂(造回包(0x1A, 0x10, 状态: 0))
        await 等到({ 设备.最近的问题 != nil }, 说明: "报没删掉")
        设备.从录音豆删除(编号a)
        await 等到({ 蓝牙.发出次数(0x1A, 0x10) == 2 }, 说明: "再删")
        蓝牙.喂(造回包(0x1A, 0x10))
        await 等到({ 设备.最近的问题 == nil }, 说明: "撤掉没删掉")
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "删完重列清单")
        蓝牙.喂(清单页([]))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        #expect(设备.设备清单.isEmpty)
    }
}

@Test @MainActor func 密钥没协商成功就不下载() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        await 台.握手到密钥协商()
        // 密钥协商不答，等到超时
        await 台.走(5)
        await 几轮()
        await 台.走(0.4)
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 1 }, 说明: "照常往下走，要清单")
        蓝牙.喂(清单页([RemoteFile(id: 编号a, durationMs: 200)]))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        await 几轮()
        #expect(!设备.密钥已就绪)
        #expect(蓝牙.发出次数(0x1A, 0x07) == 0)
        #expect(台.日志行().filter { $0.contains("自动同步：") }.isEmpty)

        // 手动点下载也不发
        设备.下载(编号a)
        await 几轮()
        #expect(蓝牙.发出次数(0x1A, 0x07) == 0)
        #expect(台.有没有日志("[错误] [设备控制器] 密钥协商 失败："))
    }
}

@Test @MainActor func 多条排队，一条传完隔一秒半再要下一条() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 200),
                                       RemoteFile(id: 编号b, durationMs: 200),
                                       RemoteFile(id: 编号c, durationMs: 200)])
        // 新的在前：先下 b，再 a，再 c
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下第一条")
        #expect(设备.下载中?.编号 == 编号b)
        #expect(设备.下载队列 == [编号a, 编号c])

        await 台.传一条(豆.文件(编号b, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.已下载的录音().count == 1 }, 说明: "b 存好")
        // 让设备歇一秒半
        await 台.走(1)
        await 几轮()
        #expect(蓝牙.发出次数(0x1A, 0x07) == 1)
        await 台.走(0.5)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "下一条")
        #expect(设备.下载中?.编号 == 编号a)
        #expect(设备.下载队列 == [编号c])

        await 台.传一条(豆.文件(编号a, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.已下载的录音().count == 2 }, 说明: "a 存好")
        await 台.走(1.5)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 3 }, 说明: "再下一条")
        await 台.传一条(豆.文件(编号c, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.已下载的录音().count == 3 }, 说明: "c 存好")
        #expect(设备.下载队列.isEmpty)
        #expect(设备.下载中 == nil)
        let 都下载了 = 设备.设备清单.allSatisfy(\.已下载)
        #expect(都下载了)
    }
}

@Test @MainActor func 下载的时候不列清单也不轮询，下载完了把欠的清单补上() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let 豆 = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 200)])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下载")
        let 文件 = 豆.文件(编号a, 秒: 0.2)
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        蓝牙.喂(文件.切片包(0))

        设备.刷新清单()
        // 下载的这十秒里，设备不紧不慢地给片（三秒没新数据会按传完处理，所以得喂）
        for 序号 in 1...8 {
            await 台.走(1)
            await 几轮()
            蓝牙.喂(文件.切片包(UInt32(序号)))
        }
        await 台.走(2)
        await 几轮()
        #expect(蓝牙.发出次数(0x1B, 0x0E) == 1)
        #expect(蓝牙.发出次数(0x01, 0x01) == 1)

        蓝牙.喂(文件.切片包(9))
        await 等到({ 台.录音库.已下载的录音()[编号a] != nil }, 说明: "存好")
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "下载完补上那次清单")
        蓝牙.喂(清单页([RemoteFile(id: 编号a, durationMs: 200)]))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        // 重列之后从录音库认出这条已经下载过，不会再下一遍
        #expect(设备.设备清单.first?.已下载 == true)
        #expect(蓝牙.发出次数(0x1A, 0x07) == 1)
    }
}

@Test @MainActor func 本地那份比设备上的短，就当没下载过重新下() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        // 上次下载时它还在录，只下到 1 秒
        try await 本机已有(台, 编号a, 时长: 1.0)
        try await 本机已有(台, 编号b, 时长: 30.0)
        _ = try await 台.连上并握手([RemoteFile(id: 编号a, durationMs: 30_000), RemoteFile(id: 编号b, durationMs: 30_000)])
        #expect(设备.设备清单.map(\.已下载) == [true, false])
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "重新下 a")
        #expect(蓝牙.最后发出() == Command.pullFile(编号a))
    }
}

// MARK: - 删除

@Test @MainActor func 从录音豆删除，成功后重列清单，下次不报不见了() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let a = RemoteFile(id: 编号a, durationMs: 200), b = RemoteFile(id: 编号b, durationMs: 200)
        // 两条都已经在录音库里，连上后不会自动去下
        try await 本机已有(台, 编号a, 时长: 0.2)
        try await 本机已有(台, 编号b, 时长: 0.2)
        let 豆 = try await 台.连上并握手([a, b])
        #expect(台.读台账().上次设备上的 == [编号a, 编号b])
        #expect(台.有没有日志("录音都同步过了"))

        设备.从录音豆删除(编号a)
        await 等到({ 蓝牙.发出次数(0x1A, 0x10) == 1 }, 说明: "发删除")
        #expect(蓝牙.最后发出() == Command.deleteFile(编号a))
        // 发命令之前就记下来并落盘：这之后断了，下次也不会把它误报成「不见了」
        #expect(台.读台账().本机删过的 == [编号a])

        蓝牙.喂(造回包(0x1A, 0x10))
        await 等到({ 设备.设备清单.count == 1 }, 说明: "清单里去掉这条")
        #expect(设备.设备清单.map(\.id) == [编号b])
        #expect(台.有没有日志("录音豆已删除 \(编号a)"))
        #expect(台.有没有日志("用户：从录音豆删除 \(编号a)"))
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 2 }, 说明: "删完重列清单")
        蓝牙.喂(清单页([b]))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
        #expect(设备.不见的录音.isEmpty)
        #expect(台.读台账().上次设备上的 == [编号b])
        // a 已经不在设备上，不用再记着「是本机删的」
        #expect(台.读台账().本机删过的.isEmpty)

        // 断开再连上，a 也不会被报成「不见了」
        蓝牙.意外断开()
        await 台.握手到密钥协商()
        try await 台.答密钥协商和清单(豆, 清单: [b])
        #expect(设备.不见的录音.isEmpty)
        #expect(台.有没有日志("连上了，上次在录音豆里的录音都还在"))
    }
}

@Test @MainActor func 录音豆不肯删，就撤回台账里的记录() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let a = RemoteFile(id: 编号a, durationMs: 200), b = RemoteFile(id: 编号b, durationMs: 200)
        try await 本机已有(台, 编号a, 时长: 0.2)
        try await 本机已有(台, 编号b, 时长: 0.2)
        _ = try await 台.连上并握手([a, b])

        设备.从录音豆删除(编号a)
        await 等到({ 蓝牙.发出次数(0x1A, 0x10) == 1 }, 说明: "发删除")
        蓝牙.喂(造回包(0x1A, 0x10, 状态: 0))
        await 等到({ 设备.最近的问题 != nil }, 说明: "删不掉")
        await 几轮()
        #expect(设备.最近的问题 == .没删掉(编号: 编号a, 原因: "删除 \(编号a) 被录音豆拒绝，状态 0x00"))
        #expect(台.读台账().本机删过的.isEmpty)
        #expect(设备.设备清单.map(\.id) == [编号b, 编号a])
        #expect(台.有没有日志("[错误] [设备控制器] 删除 \(编号a) 失败："))
    }
}
