import AVFoundation
@testable import BeanKit
import CryptoKit
import Foundation
import Testing
@testable import SoundcoreKit

// MARK: - 假蓝牙

/// 假蓝牙：记下控制器让它发的帧，测试往里喂回包、拨连接状态。做法照着 BLEClient 来。
final class 假蓝牙: 蓝牙传输 {
    var 连接状态: 蓝牙状态 = .蓝牙没开 {
        didSet { if 连接状态 != oldValue { 状态变了(连接状态) } }
    }
    var 有记住的设备 = false
    var 上次设备: 找到的设备?
    var 上次设备识别码: String? { 上次设备?.识别码 }
    var 记住的设备: 找到的设备? { 上次设备 }
    private(set) var 当前设备: 找到的设备?
    var 连上的名字: String? = "soundcore Work"
    var 状态变了: (蓝牙状态) -> Void = { _ in }
    var 找到了: ([找到的设备]) -> Void = { _ in }
    var 收到帧: (Packet) -> Void = { _ in }
    var 有话说: (String) -> Void = { _ in }

    private(set) var 动作: [String] = []
    private(set) var 连接目标: UUID?
    private(set) var 发出的帧: [Data] = []
    private var 看到的: [找到的设备] = []

    func 启动() { 动作.append("启动") }

    func 开始扫描() {
        动作.append("开始扫描")
        看到的 = []
        if 连接状态 != .已连上 { 连接状态 = .正在扫描 }
        找到了([])
    }

    func 连接(_ id: UUID) {
        动作.append("连接")
        连接目标 = id
        连接状态 = .正在连接
    }

    func 停止扫描() {
        guard 连接状态 == .正在扫描 else { return }
        动作.append("停止扫描")
        连接状态 = .没连接
    }

    func 是上次的设备(_ 设备: 找到的设备) -> Bool { 设备.id == 上次设备?.id }

    func 回连() {
        动作.append("回连")
        if 有记住的设备 { 连接状态 = .正在连接 }
    }

    func 断开(忘记设备: Bool) {
        动作.append(忘记设备 ? "断开并忘记" : "断开")
        if 忘记设备 { 清除回连目标() }
        连接目标 = nil
        当前设备 = nil
        连接状态 = .没连接
    }

    func 清除回连目标() {
        有记住的设备 = false
        上次设备 = nil
    }

    func 发送(_ 帧: Data) { 发出的帧.append(帧) }

    // MARK: 测试用的

    /// 「蓝牙打开了」的回调到了。真蓝牙是启动后过一会儿才来。
    func 蓝牙就绪() { 连接状态 = .没连接 }

    /// 传输按记住的设备去找上次那台。
    func 去找上次的设备() { 连接状态 = .正在连接 }

    /// 通道通了。真蓝牙这时候会记住这台。
    func 通道就绪(_ 目标: 找到的设备? = nil) {
        当前设备 = 目标
        if let 目标 { 上次设备 = 目标 }
        有记住的设备 = true
        连接状态 = .已连上
    }

    func 尝试结束(_ 目标: 找到的设备) {
        guard 连接目标 == 目标.id else { return }
        通道就绪(目标)
    }

    /// 走远、休眠这类意外断开。真蓝牙紧接着会自己挂回连。
    func 意外断开() {
        连接状态 = .没连接
        回连()
    }

    func 广播(_ 设备: 找到的设备) {
        看到的.append(设备)
        找到了(看到的)
    }

    func 喂(_ 包: Packet) { 收到帧(包) }

    func 发出次数(_ 类型: UInt8, _ 编号: UInt8) -> Int {
        发出的帧.filter { $0[$0.startIndex + 5] == 类型 && $0[$0.startIndex + 6] == 编号 }.count
    }

    func 最后发出() -> Data? { 发出的帧.last }
}

/// 扫描看到的一台设备。
func 一台设备(_ 名字: String, 录音豆: Bool = true, MAC: String? = "AA:BB:CC:DD:EE:01") -> 找到的设备 {
    找到的设备(FoundDevice(id: UUID(), name: 名字, rssi: -50, mac: MAC, bound: true, isBean: 录音豆))
}

// MARK: - 假时间

/// 控制器的「等 N 秒」都挂在这里，测试把时间往前推，到期的等待才被放行。
@MainActor final class 假时间 {
    let 时钟: 假时钟
    private var 挂着的: [(到期: Date, 续: CheckedContinuation<Void, Never>)] = []

    init(时钟: 假时钟) { self.时钟 = 时钟 }

    func 等待(_ 秒: TimeInterval) async {
        await withCheckedContinuation { 续 in 挂着的.append((时钟.现在.addingTimeInterval(秒), 续)) }
    }

    /// 时间往前走这么多秒，到期的等待都被放行。
    func 推进(_ 秒: TimeInterval) {
        时钟.走(秒)
        let 到期 = 挂着的.filter { $0.到期 <= 时钟.现在 }
        挂着的.removeAll { $0.到期 <= 时钟.现在 }
        for 等 in 到期 { 等.续.resume() }
    }

    /// 收尾：把还挂着的等待全放行，让后台任务走完。
    func 放行全部() {
        let 全部 = 挂着的
        挂着的 = []
        for 等 in 全部 { 等.续.resume() }
    }
}

/// 让出主线程几轮，等被放行的后台任务跑一步。
func 几轮(_ 次数: Int = 200) async {
    for _ in 0..<次数 { await Task.yield() }
}

/// 等到 条件 成立。等不到就记一条测试问题，不让它悄悄过。
@MainActor func 等到(_ 条件: () -> Bool, 说明: String = "") async {
    // 后台存盘走的是真实时间，这里除了让出主线程，也得真等一小会儿。最多等 10 秒。
    let 起 = Date.now
    while !条件(), Date.now.timeIntervalSince(起) < 10 {
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    if !条件() { Issue.record("等不到：\(说明)") }
}

// MARK: - 造回包

/// 造一个设备回包：09 FF 00 00 | 状态 | type | id | 长度 | 载荷 | 校验和
func 造回包(_ 类型: UInt8, _ 编号: UInt8, 状态: UInt8 = 1, 载荷: [UInt8] = []) -> Packet {
    let 总长 = 10 + 载荷.count
    var b: [UInt8] = [0x09, 0xFF, 0, 0, 状态, 类型, 编号, UInt8(总长 & 0xFF), UInt8(总长 >> 8)] + 载荷
    b.append(Frame.checksum(b[...]))
    return Packet(raw: b)
}

/// 设备信息回包的载荷，顺序照 DeviceInfo.init(packet:)。电量档位 6 是 70%。
func 设备信息载荷(电量: UInt8 = 6, 充电中: Bool = false, 录音中: Bool = false,
                  总: UInt32 = 7_000_000, 剩余: UInt32 = 5_000_000) -> [UInt8] {
    var p: [UInt8] = [1, 电量, 充电中 ? 1 : 0]
    p += Array("04.92".utf8)
    p += Array("007F1D04CCA3____".utf8)
    p += le32(总)
    p += le32(剩余)
    p += [0]
    p += Array("1.2.2".utf8)
    p += [9]
    p += [1, 2, 3, 4, 5, 6]
    p += [0, 1, 2, 1]
    p += [1, 录音中 ? 1 : 0]
    return p
}

/// 一页清单回包（1B 0E）：条数 ｜ 每条 12 字节（编号、结束时间、时长毫秒）｜ 当前文件。
func 清单页(_ 文件们: [RemoteFile], 当前文件: UInt32 = 0) -> Packet {
    var 载荷: [UInt8] = le16(文件们.count)
    for 文件 in 文件们 {
        载荷 += le32(文件.id)
        载荷 += le32(0)
        载荷 += le32(文件.durationMs)
    }
    载荷 += le32(当前文件)
    return 造回包(0x1B, 0x0E, 载荷: 载荷)
}

/// 录音控制回包（18 82）：设备把操作回显出来。
func 录音控制回包(_ 操作: UInt8, 状态: UInt8 = 1) -> Packet {
    造回包(0x18, 0x82, 状态: 状态, 载荷: [操作])
}

// MARK: - 假录音豆

/// 测试里的假录音豆：握手时答密钥协商，之后照 BeanKit 的算法把文件加密。
@MainActor final class 假录音豆 {
    let 设备密钥 = P256.KeyAgreement.PrivateKey()
    private(set) var 会话密钥: [UInt8] = []
    private(set) var 共享密钥: [UInt8] = []

    /// 用自己的私钥和控制器发来的公钥算共享密钥，按设备那边的格式回包（设备公钥 65 字节 + 共享密钥 32 字节）。
    func 答密钥协商(_ 蓝牙: 假蓝牙, 对 发出的帧: Data) throws {
        let 对方 = try P256.KeyAgreement.PublicKey(x963Representation: 发出的帧.dropFirst(9).dropLast())
        let 共享 = try 设备密钥.sharedSecretFromKeyAgreement(with: 对方).withUnsafeBytes { Array($0) }
        共享密钥 = 共享
        会话密钥 = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: 共享), salt: Data([1, 2, 3]),
                                          info: Data([1, 2, 3]), outputByteCount: 32).withUnsafeBytes { Array($0) }
        蓝牙.喂(造回包(0x2E, 0x01, 载荷: Array(设备密钥.publicKey.x963Representation) + 共享))
    }

    /// 造一条录音豆那边的加密录音。明文有一定的规律，解出来对不对一看就知道。
    func 文件(_ 编号: UInt32, 秒: Double, 标记: Set<UInt32> = []) -> 假设备的文件 {
        let 片数 = Int((秒 / 0.02).rounded())
        return 假设备的文件(编号: 编号, 片数: 片数, 文件密钥: (0..<32).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ 1) },
                          nonce: (0..<16).map { UInt8(0xA0 &+ $0) }, 会话随机数: (0..<16).map { UInt8(0x10 &+ $0) }, 标记: 标记)
    }
}

/// 假录音豆上的一条加密录音。
struct 假设备的文件 {
    let 编号: UInt32
    let 片数: Int
    let 文件密钥: [UInt8]
    let nonce: [UInt8]
    let 会话随机数: [UInt8]
    /// 哪几片带着重点标记
    let 标记: Set<UInt32>

    /// 解密后应该得到的音频：真的 Opus 包，每片正好 160 字节。
    var 明文: [UInt8] { 真包.取(片数).flatMap { Array($0) } }
    /// 设备说要传多少字节音频。
    var 字节数: Int { 片数 * 160 }

    /// 文件头回包（1A 07），整帧 97 字节。结果码是 0，也可以故意给别的。
    func 文件头包(会话密钥: [UInt8], 结果码: UInt8 = 0) -> Packet {
        let 包起来的 = aesCTR(key: 会话密钥, iv: 会话随机数, data: Array("soundcored3200".utf8) + 文件密钥)!
        var 载荷 = le32(编号)
        载荷 += le32(UInt32(片数 * 166))
        载荷 += nonce
        载荷 += 包起来的
        载荷 += 会话随机数
        载荷 += [结果码]
        return 造回包(0x1A, 0x07, 载荷: 载荷)
    }

    /// 第 序号 片的切片回包（1A 08）。计数器 = 文件 nonce 前 12 字节 ‖ 大端(序号 × 10)。
    func 切片包(_ 序号: UInt32, 标志: UInt8? = nil) -> Packet {
        let c = 序号 &* 10
        var iv = Array(nonce.prefix(12))
        iv += [UInt8(truncatingIfNeeded: c >> 24)]
        iv += [UInt8(truncatingIfNeeded: c >> 16)]
        iv += [UInt8(truncatingIfNeeded: c >> 8)]
        iv += [UInt8(truncatingIfNeeded: c)]
        let 密文 = aesCTR(key: 文件密钥, iv: iv, data: Array(明文[Int(序号) * 160..<(Int(序号) + 1) * 160]))!
        var 载荷 = le32(序号)
        载荷 += [标志 ?? (标记.contains(序号) ? 1 : 0)]
        载荷 += 密文
        载荷 += [0]
        return 造回包(0x1A, 0x08, 载荷: 载荷)
    }

    /// 整段密文拼起来，检查日志里有没有漏出去时用。
    var 开头几片的密文: [UInt8] {
        (0..<min(片数, 3)).flatMap { 片 in
            Array(切片包(UInt32(片)).payload.dropFirst(5).prefix(160))
        }
    }
}

// MARK: - 真的 Opus 包

/// 真的 Opus 包，解码器认得的那种。用系统的编码器编一秒 440 赫的正弦波：恒定 64 kbps，每包正好 160 字节，
/// 和录音豆给的格式一样。编一次留着，后面的片反复用这一秒的。
enum 真包 {
    static let 一秒: [Data] = 编(秒: 1)

    /// 要 几片 就给几片。
    static func 取(_ 几片: Int) -> [Data] { (0..<几片).map { 一秒[$0 % 一秒.count] } }

    private static func 编(秒: Int) -> [Data] {
        let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false)!
        let opus = OpusDecoder.opusFormat()!
        let 编码器 = AVAudioConverter(from: pcm, to: opus)!
        编码器.bitRate = 64_000
        编码器.bitRateStrategy = AVAudioBitRateStrategy_Constant
        let 源 = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: AVAudioFrameCount(48000 * 秒))!
        源.frameLength = 源.frameCapacity
        for i in 0..<Int(源.frameLength) { 源.floatChannelData![0][i] = 0.5 * sin(Float(i) * 2 * .pi * 440 / 48000) }
        nonisolated(unsafe) var 待编码: AVAudioPCMBuffer? = 源
        var 包: [Data] = []
        while true {
            let 出 = AVAudioCompressedBuffer(format: opus, packetCapacity: 8, maximumPacketSize: 1500)
            var 错: NSError?
            let 状态 = 编码器.convert(to: 出, error: &错) { _, st in
                if let b = 待编码 { 待编码 = nil; st.pointee = .haveData; return b }
                st.pointee = .endOfStream; return nil
            }
            for n in 0..<Int(出.packetCount) {
                let d = 出.packetDescriptions![n]
                包.append(Data(bytes: 出.data.advanced(by: Int(d.mStartOffset)), count: Int(d.mDataByteSize)))
            }
            if 状态 != .haveData { break }
        }
        return 包
    }
}

/// 两个时刻列表是不是一样，差一点点也算一样（0.02 × 序号 这种乘法有舍入）。
func 差不多(_ 一: [TimeInterval], _ 二: [TimeInterval]) -> Bool {
    一.count == 二.count && zip(一, 二).allSatisfy { abs($0 - $1) < 1e-9 }
}

/// 这些片段在日志里都得有：要结尾的 得是某一行的结尾，要含有的 出现在某一行里就行。返回找不到的。
@MainActor func 日志里缺的(_ 台: 设备测试台, 要结尾的: [String] = [], 要含有的: [String] = []) -> [String] {
    let 行 = 台.日志行()
    var 缺 = 要结尾的.filter { 片段 in !行.contains { $0.hasSuffix(片段) } }
    缺 += 要含有的.filter { 片段 in !行.contains { $0.contains(片段) } }
    return 缺
}

// MARK: - 测试环境

/// 一间测试环境：临时目录里放日志、设备台账、录音库；蓝牙和时间都是假的。
@MainActor final class 设备测试台 {
    let 目录: URL
    let 时钟: 假时钟
    let 时间: 假时间
    let 蓝牙: 假蓝牙
    let 录音库: 本机录音库
    let 设备: 设备控制器
    /// 已经答过几条设备信息。轮询问的也要答，靠它数着。
    private(set) var 答过的设备信息 = 0

    private init(目录: URL, 时钟: 假时钟, 时间: 假时间, 蓝牙: 假蓝牙, 录音库: 本机录音库, 设备: 设备控制器) {
        self.目录 = 目录
        self.时钟 = 时钟
        self.时间 = 时间
        self.蓝牙 = 蓝牙
        self.录音库 = 录音库
        self.设备 = 设备
    }

    static func 搭(先放台账: 设备台账? = nil) throws -> 设备测试台 {
        let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent("设备控制器测试-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
        let 时钟 = 假时钟(这一天(2026, 12, 9, 12))
        let 时间 = 假时间(时钟: 时钟)
        let 日志器 = SoundcoreKit.日志器(时钟: { 时钟.现在 }, 日历: 测试日历)
        try 日志器.配置(目录: 目录)
        let 台账文件 = 目录.appendingPathComponent("设备台账.json")
        if let 先放台账 { try 先放台账.存(到: 台账文件) }
        let 录音库 = try 本机录音库(目录: 目录.appendingPathComponent("录音", isDirectory: true))
        let 蓝牙 = 假蓝牙()
        let 设备 = try 设备控制器(蓝牙: 蓝牙, 录音库: 录音库, 台账文件: 台账文件, 日志器: 日志器,
                                时钟: { 时钟.现在 }, 等待: { [时间] 秒 in await 时间.等待(秒) })
        return 设备测试台(目录: 目录, 时钟: 时钟, 时间: 时间, 蓝牙: 蓝牙, 录音库: 录音库, 设备: 设备)
    }

    /// 搭一间，跑 完了 收拾干净。中间抛错也收拾。
    static func 用(先放台账: 设备台账? = nil, _ 跑: (设备测试台) async throws -> Void) async throws {
        let 台 = try 搭(先放台账: 先放台账)
        do { try await 跑(台) } catch { await 台.拆(); throw error }
        await 台.拆()
    }

    /// 停掉后台任务，等它们走完，再删临时目录。
    func 拆() async {
        设备.关掉()
        时间.放行全部()
        await 几轮(2000)
        // 存盘在后台线程上做，多等它一会儿，别在目录删掉之后还往里写
        try? await Task.sleep(for: .milliseconds(300))
        await 几轮()
        do { try FileManager.default.removeItem(at: 目录) }
        catch { Issue.record("临时目录删不掉：\(error)") }
    }

    var 台账文件: URL { 目录.appendingPathComponent("设备台账.json") }
    var 录音目录: URL { 目录.appendingPathComponent("录音", isDirectory: true) }

    // 下面三个读文件的都不抛错，这样断言里不用写 try（断言宏对 try 的位置很挑剔）。读不了就记一条测试问题，不会悄悄过。
    func 读台账() -> 设备台账 {
        do { return try 设备台账(文件: 台账文件) }
        catch { Issue.record("读不了设备台账：\(error)"); return 设备台账() }
    }

    func 日志文本() -> String {
        do { return try String(contentsOf: 目录.appendingPathComponent("Soundcore-2026-12-09.log"), encoding: .utf8) }
        catch { Issue.record("读不了日志：\(error)"); return "" }
    }

    func 日志行() -> [String] { 拆行(日志文本()) }

    func 有没有日志(_ 片段: String) -> Bool { 日志行().contains { $0.contains(片段) } }

    /// 让出主线程几轮，再把时间往前走，最后真等一小会儿。
    /// 前面让几轮：刚被回包放行的后台任务要先跑到它登记「等 N 秒」的那一步，不然这次拨表它等不到。
    /// 后面真等：被这次拨表放行的任务要跑完，测试接着断言「这时还没发生」才作数。光让出主线程不够，任务链有几跳，没跑完就去看，改坏的代码也能蒙混过去。
    func 走(_ 秒: TimeInterval) async {
        await 几轮()
        时间.推进(秒)
        try? await Task.sleep(for: .milliseconds(30))
    }

    func 等发出(_ 数: Int, 说明: String = "") async {
        await 等到({ 蓝牙.发出的帧.count >= 数 }, 说明: "发出第 \(数) 条帧。\(说明)")
    }

    func 答设备信息(录音中: Bool = false) {
        答过的设备信息 += 1
        蓝牙.喂(造回包(0x01, 0x01, 载荷: 设备信息载荷(录音中: 录音中)))
    }

    /// 轮询和别的环节都可能问过设备信息，问了几条就答几条。
    func 答掉欠的设备信息(录音中: Bool = false) {
        while 答过的设备信息 < 蓝牙.发出次数(0x01, 0x01) { 答设备信息(录音中: 录音中) }
    }

    /// 蓝牙连上，一路握手到密钥协商发出去。之后由测试答密钥协商。
    /// 帧数按「比进来时多几次」数：断开重连的测试里，前面已经握过手了。
    func 握手到密钥协商(录音中: Bool = false) async {
        let 之前的 = (设备信息: 蓝牙.发出次数(0x01, 0x01), 对时: 蓝牙.发出次数(0x01, 0xA6), 协商: 蓝牙.发出次数(0x2E, 0x01))
        蓝牙.通道就绪()
        await 等到({ 蓝牙.发出次数(0x01, 0x01) == 之前的.设备信息 + 1 }, 说明: "握手第一步设备信息")
        答设备信息(录音中: 录音中)
        await 走(0.4)
        await 等到({ 蓝牙.发出次数(0x01, 0xA6) == 之前的.对时 + 1 }, 说明: "对时")
        蓝牙.喂(造回包(0x01, 0xA6))
        await 走(0.3)
        await 等到({ 蓝牙.发出次数(0x2E, 0x01) == 之前的.协商 + 1 }, 说明: "密钥协商")
    }

    /// 接着答密钥协商和第一页清单。清单不满一页时，答完这一页清单就结束了。
    func 答密钥协商和清单(_ 豆: 假录音豆, 清单: [RemoteFile], 当前文件: UInt32 = 0) async throws {
        let 之前的清单 = 蓝牙.发出次数(0x1B, 0x0E)
        try 豆.答密钥协商(蓝牙, 对: 蓝牙.最后发出()!)
        await 走(0.4)
        await 等到({ 蓝牙.发出次数(0x1B, 0x0E) == 之前的清单 + 1 }, 说明: "要清单第 0 页")
        蓝牙.喂(清单页(清单, 当前文件: 当前文件))
        await 等到({ !设备.正在列清单 }, 说明: "清单结束")
    }

    /// 蓝牙连上，一路握手到清单答完、同步排上。
    func 连上并握手(_ 清单: [RemoteFile], 当前文件: UInt32 = 0, 录音中: Bool = false) async throws -> 假录音豆 {
        await 握手到密钥协商(录音中: 录音中)
        let 豆 = 假录音豆()
        try await 答密钥协商和清单(豆, 清单: 清单, 当前文件: 当前文件)
        return 豆
    }

    /// 把一条录音从文件头传到传完。
    func 传一条(_ 文件: 假设备的文件, 豆: 假录音豆, 几片: Int? = nil) async {
        蓝牙.喂(文件.文件头包(会话密钥: 豆.会话密钥))
        await 几轮()
        for 序号 in 0..<(几片 ?? 文件.片数) { 蓝牙.喂(文件.切片包(UInt32(序号))) }
        await 几轮()
        var 传完载荷: [UInt8] = [0]
        传完载荷 += le32(UInt32(文件.片数 * 20))
        传完载荷 += le32(文件.编号)
        蓝牙.喂(造回包(0x1A, 0x0A, 载荷: 传完载荷))
    }
}
