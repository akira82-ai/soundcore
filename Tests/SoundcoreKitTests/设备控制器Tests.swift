@testable import BeanKit
import CryptoKit
import Foundation
import Testing
@testable import SoundcoreKit

private let 编号a: UInt32 = 1_794_449_364
private let 编号b: UInt32 = 1_794_449_500
private let 编号c: UInt32 = 1_794_449_200

// MARK: - 自动连接

@Test @MainActor func 没有记住的设备时启动后自动扫描() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        设备.启动()
        #expect(蓝牙.动作 == ["启动"])
        #expect(设备.连接状态 == .蓝牙没开)

        蓝牙.蓝牙就绪()
        // 隔 1.5 秒才扫：蓝牙刚就绪时传输会先去找上次的设备，等它一步
        await 台.走(1)
        await 几轮()
        #expect(设备.连接状态 == .没连接)
        #expect(蓝牙.动作 == ["启动"])

        await 台.走(0.5)
        await 几轮()
        #expect(蓝牙.动作 == ["启动", "开始扫描"])
        #expect(设备.连接状态 == .正在扫描)
        #expect(台.有没有日志("没有记住的设备，开始扫描"))
    }
}

@Test @MainActor func 有记住的设备时交给传输去找，控制器不抢着扫描() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        蓝牙.有记住的设备 = true
        设备.启动()
        #expect(台.有没有日志("启动，记着上次的设备"))
        蓝牙.蓝牙就绪()
        // 真蓝牙紧接着就按记住的设备去找
        蓝牙.去找上次的设备()
        #expect(设备.连接状态 == .正在连接)
        #expect(设备.在等上次的设备)

        await 台.走(1.5)
        await 几轮()
        #expect(蓝牙.动作 == ["启动"])
        #expect(设备.连接状态 == .正在连接)
    }
}

@Test @MainActor func 启动时蓝牙已经就绪，没有通知也自己开始扫描() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        // 蓝牙上电很快时，控制器启动那一刻读到的已经是「没连接」，之后状态不再变，就不会再有通知
        蓝牙.连接状态 = .没连接
        设备.启动()
        #expect(设备.连接状态 == .没连接)
        #expect(蓝牙.动作 == ["启动"])

        await 台.走(1.5)
        #expect(蓝牙.动作 == ["启动", "开始扫描"])
        #expect(设备.连接状态 == .正在扫描)
        #expect(台.有没有日志("没有记住的设备，开始扫描"))
    }
}

@Test @MainActor func 启动时蓝牙已经就绪，记着上次的设备就去找它() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        蓝牙.有记住的设备 = true
        蓝牙.连接状态 = .没连接
        设备.启动()
        #expect(台.有没有日志("启动，记着上次的设备"))

        await 台.走(1)
        #expect(蓝牙.动作 == ["启动"])
        await 台.走(0.5)
        #expect(蓝牙.动作 == ["启动", "回连"])
        #expect(设备.连接状态 == .正在连接)
        #expect(设备.在等上次的设备)
        #expect(!蓝牙.动作.contains("开始扫描"))
    }
}

@Test @MainActor func 等上次的设备30秒没出现就转普通扫描() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        蓝牙.有记住的设备 = true
        设备.启动()
        蓝牙.蓝牙就绪()
        蓝牙.去找上次的设备()
        #expect(设备.在等上次的设备)

        await 台.走(29)
        await 几轮()
        #expect(设备.连接状态 == .正在连接)

        await 台.走(1)
        await 几轮()
        #expect(设备.连接状态 == .正在扫描)
        #expect(!设备.在等上次的设备)
        #expect(蓝牙.动作 == ["启动", "断开", "开始扫描"])
        #expect(蓝牙.有记住的设备)     // 只是不等了，上次那台没忘
        #expect(台.有没有日志("等上次的设备 30 秒没出现，转普通扫描"))

        // 转成扫描之后，「没连上 1.5 秒后再连」不会再插一手
        await 台.走(5)
        await 几轮()
        #expect(蓝牙.动作 == ["启动", "断开", "开始扫描"])
    }
}

@Test @MainActor func 附近只有一颗录音豆就等一下直接连() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        设备.启动()
        蓝牙.蓝牙就绪()
        await 台.走(1.5)
        await 几轮()
        // 旁边还有别的蓝牙设备，不算
        蓝牙.广播(一台设备("别人的耳机", 录音豆: false))
        蓝牙.广播(一台设备("soundcore Work"))

        // 等的那 1.2 秒里先不连
        await 台.走(1)
        await 几轮()
        #expect(蓝牙.动作 == ["启动", "开始扫描"])

        await 台.走(0.2)
        await 几轮()
        #expect(蓝牙.动作 == ["启动", "开始扫描", "连接"])
        #expect(设备.连接状态 == .正在连接)
        #expect(设备.设备名 == "soundcore Work")
        #expect(台.有没有日志("附近只有一颗录音豆「soundcore Work」，自动连上"))
    }
}

@Test @MainActor func 等的那一下冒出第二颗录音豆就不连() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        设备.启动()
        蓝牙.蓝牙就绪()
        await 台.走(1.5)
        await 几轮()
        蓝牙.广播(一台设备("第一颗"))
        await 台.走(0.5)
        蓝牙.广播(一台设备("第二颗"))
        await 台.走(2)
        await 几轮()
        #expect(设备.连接状态 == .正在扫描)
        #expect(蓝牙.动作 == ["启动", "开始扫描"])
        #expect(设备.发现的设备.map(\.名字) == ["第一颗", "第二颗"])
    }
}

@Test @MainActor func 主动断开后不再自动连，上次那台没忘() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        _ = try await 台.连上并握手([])
        let 扫描次数 = { 蓝牙.动作.filter { $0 == "开始扫描" }.count }
        let 断开前 = 扫描次数()

        设备.断开()
        #expect(蓝牙.动作.last == "断开")
        #expect(蓝牙.有记住的设备)
        #expect(设备.连接状态 == .没连接)
        #expect(设备.设备信息 == nil)
        #expect(台.有没有日志("用户：断开连接"))

        await 台.走(120)
        await 几轮()
        #expect(设备.连接状态 == .没连接)
        #expect(扫描次数() == 断开前)
        #expect(!蓝牙.动作.contains("回连"))

        // 点了重新扫描，自动连接就恢复
        设备.重新扫描()
        #expect(设备.连接状态 == .正在扫描)
        #expect(台.有没有日志("用户：重新扫描"))
    }
}

@Test @MainActor func 意外断开后传输自己回连，连回来接着握手接着同步() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        let a = RemoteFile(id: 编号a, durationMs: 200), b = RemoteFile(id: 编号b, durationMs: 200)
        let 豆 = try await 台.连上并握手([a, b])
        // 新的在前，先下 b
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 1 }, 说明: "开始下 b")
        #expect(设备.下载中?.编号 == 编号b)

        // 下到一半走远了
        蓝牙.意外断开()
        #expect(设备.连接状态 == .正在连接)
        #expect(设备.在等上次的设备)
        #expect(设备.设备信息 == nil)
        #expect(!设备.密钥已就绪)
        #expect(设备.设备清单.isEmpty)
        #expect(设备.下载中 == nil)
        #expect(设备.下载队列.isEmpty)
        #expect(设备.最近的问题 == .没下载下来(编号: 编号b, 原因: "连接断开，下载中断"))
        #expect(台.有没有日志("\(编号b) 没下载下来：连接断开，下载中断"))

        // 设备回来了：重新握手，清单和密钥都到了再接着下
        await 台.握手到密钥协商()
        try await 台.答密钥协商和清单(豆, 清单: [a, b])
        #expect(设备.密钥已就绪)
        #expect(设备.连接状态 == .已连上)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 2 }, 说明: "连回来重新下 b")

        await 台.传一条(豆.文件(编号b, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.已下载的录音()[编号b] != nil }, 说明: "b 存好")
        // 下一条要等设备歇一秒半
        await 台.走(1.5)
        await 等到({ 蓝牙.发出次数(0x1A, 0x07) == 3 }, 说明: "隔一秒半下 a")
        #expect(蓝牙.最后发出() == Command.pullFile(编号a))
        await 台.传一条(豆.文件(编号a, 秒: 0.2), 豆: 豆)
        await 等到({ 台.录音库.已下载的录音().count == 2 }, 说明: "a 存好")
    }
}

// MARK: - 握手

@Test @MainActor func 握手依次发设备信息对时密钥协商清单，间隔照豆仓() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙
        蓝牙.通道就绪()
        await 台.等发出(1)
        #expect(蓝牙.发出的帧[0] == Command.deviceInfo())
        // 不到 0.4 秒不发下一条
        台.答设备信息()
        await 台.走(0.3)
        await 几轮()
        #expect(蓝牙.发出的帧.count == 1)
        await 台.走(0.1)
        await 台.等发出(2)
        #expect(蓝牙.发出的帧[1] == Command.syncTime(台.时钟.现在, timeZone: .current))

        蓝牙.喂(造回包(0x01, 0xA6))
        await 台.走(0.2)
        await 几轮()
        #expect(蓝牙.发出的帧.count == 2)
        await 台.走(0.1)
        await 台.等发出(3)
        // 密钥协商发的是自己的公钥，65 字节
        let 握手帧 = try #require(蓝牙.最后发出())
        #expect(握手帧.count == 75)
        #expect(握手帧[5] == 0x2E && 握手帧[6] == 0x01)

        let 豆 = 假录音豆()
        try 豆.答密钥协商(蓝牙, 对: 握手帧)
        await 台.走(0.3)
        await 几轮()
        #expect(蓝牙.发出的帧.count == 3)
        await 台.走(0.1)
        await 台.等发出(4)
        #expect(蓝牙.最后发出() == Command.listFiles(page: 0))
        蓝牙.喂(清单页([]))
        await 等到({ !台.设备.正在列清单 }, 说明: "清单结束")
    }
}

@Test @MainActor func 握手到一半断了，等着的命令立刻按没连上结掉() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        蓝牙.通道就绪()
        await 等到({ 蓝牙.发出次数(0x01, 0x01) == 1 }, 说明: "握手第一步设备信息")

        // 设备还没回，就走远了。等着的这条不用等到超时，当场按没连上结掉
        蓝牙.意外断开()
        await 等到({ 台.有没有日志("[错误] [设备控制器] 设备信息 失败：录音豆没连上，耗时 0 毫秒") }, 说明: "当场结掉")
        // 断了就不再往下握手
        await 台.走(1)
        #expect(蓝牙.发出次数(0x01, 0xA6) == 0)
    }
}

@Test @MainActor func 设备信息变成电量存储固件，密钥就绪，清单回来() async throws {
    try await 设备测试台.用 { 台 in
        let 设备 = 台.设备
        let a = RemoteFile(id: 编号a, durationMs: 25_720), b = RemoteFile(id: 编号b, durationMs: 5000), c = RemoteFile(id: 编号c, durationMs: 1000)
        _ = try await 台.连上并握手([a, b, c])

        let 信息 = try #require(设备.设备信息)
        #expect(信息.micBattery == 70)
        #expect(!信息.micCharging)
        #expect(信息.firmware == "04.92")
        #expect(信息.usedKB == 2_000_000)
        #expect(!信息.recording)
        #expect(设备.设备名 == "soundcore Work")
        #expect(设备.密钥已就绪)
        #expect(设备.录音状态 == .没在录)
        // 新的排前面
        #expect(设备.设备清单.map(\.id) == [编号b, 编号a, 编号c])
        #expect(设备.设备清单.map(\.已下载) == [false, false, false])
        #expect(台.有没有日志("设备信息：电量 70%，存储 已用 1953 兆 / 共 6835 兆，固件 04.92"))
        #expect(台.有没有日志("清单：录音豆里 3 条，本机还没有 3 条"))
    }
}

@Test @MainActor func 握手哪一步等不到回包也照常往下走() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙
        蓝牙.通道就绪()
        await 台.等发出(1)
        // 设备信息不答
        await 台.走(5)
        await 几轮()
        #expect(蓝牙.发出的帧.count == 1)
        await 台.走(0.4)
        await 台.等发出(2)
        #expect(蓝牙.最后发出() == Command.syncTime(台.时钟.现在, timeZone: .current))
        #expect(台.设备.设备信息 == nil)

        蓝牙.喂(造回包(0x01, 0xA6))
        await 台.走(0.3)
        await 台.等发出(3)
        // 密钥协商也不答
        await 台.走(5)
        await 几轮()
        await 台.走(0.4)
        await 台.等发出(4)
        #expect(蓝牙.最后发出() == Command.listFiles(page: 0))
        #expect(!台.设备.密钥已就绪)
        蓝牙.喂(清单页([]))
        await 等到({ !台.设备.正在列清单 }, 说明: "清单结束")

        #expect(台.有没有日志("[错误] [设备控制器] 设备信息 失败：设备信息 等了 5 秒没有回包，耗时 5000 毫秒"))
        #expect(台.有没有日志("[错误] [设备控制器] 密钥协商 失败："))
    }
}

@Test @MainActor func 设备回的不是成功状态算这一步失败() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙
        蓝牙.通道就绪()
        await 台.等发出(1)
        蓝牙.喂(造回包(0x01, 0x01, 状态: 0, 载荷: 设备信息载荷()))
        await 几轮()
        #expect(台.设备.设备信息 == nil)
        #expect(台.有没有日志("[错误] [设备控制器] 设备信息 失败：设备信息 被录音豆拒绝，状态 0x00，耗时 0 毫秒"))
        await 台.走(0.4)
        await 台.等发出(2)
        #expect(蓝牙.发出次数(0x01, 0xA6) == 1)
    }
}

@Test @MainActor func 每条命令都记了调用耗时成败，每个帧都记了收发() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙
        _ = try await 台.连上并握手([])

        let 帧 = 蓝牙.发出的帧
        #expect(帧.count == 4)
        var 要结尾的 = [
            "[调试] [设备控制器] 调用 设备信息",
            "[常规] [设备控制器] 设备信息 成功，耗时 0 毫秒",
            "[调试] [设备控制器] 调用 对时",
            "[常规] [设备控制器] 对时 成功，耗时 0 毫秒",
            "[调试] [设备控制器] 调用 密钥协商",
            "[常规] [设备控制器] 密钥协商 成功，耗时 0 毫秒",
            "[调试] [设备控制器] 调用 清单第 0 页",
            "[常规] [设备控制器] 清单第 0 页 成功，耗时 0 毫秒",
            "[常规] [设备控制器] 密钥协商成功",
            "[常规] [设备控制器] 录音都同步过了",
            "[调试] [蓝牙] ← 2E 01 密钥协商回包，状态 0x01，长度 107 字节（内容不记）",
            // 对时的回包是实测抓到过的那一帧
            "[调试] [蓝牙] ← 09 FF 00 00 01 01 A6 0A 00 BA",
        ]
        // 发出去的帧整帧十六进制都在
        要结尾的 += 帧.map { "[调试] [蓝牙] → " + Array($0).hex }
        要结尾的 += ["[调试] [蓝牙] ← " + 造回包(0x01, 0x01, 载荷: 设备信息载荷()).raw.hex,
                     "[调试] [蓝牙] ← " + 清单页([]).raw.hex]
        #expect(日志里缺的(台, 要结尾的: 要结尾的) == [])

        // 收到几帧、发出几帧，日志里就各有一行，没有漏的
        let 行 = 台.日志行()
        #expect(行.filter { $0.contains("] → ") }.count == 帧.count)
        #expect(行.filter { $0.contains("] ← ") }.count == 4)
        #expect(行.filter { $0.contains("调用 ") }.count == 4)
    }
}

@Test @MainActor func 密钥协商两边对不上就不算就绪() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙
        await 台.握手到密钥协商()
        // 设备算出的共享密钥和这边的不一样
        let 设备密钥 = P256.KeyAgreement.PrivateKey()
        蓝牙.喂(造回包(0x2E, 0x01, 载荷: Array(设备密钥.publicKey.x963Representation) + [UInt8](repeating: 0x5A, count: 32)))
        #expect(!台.设备.密钥已就绪)
        #expect(台.有没有日志("密钥协商失败：两边算出的共享密钥对不上"))
    }
}

@Test @MainActor func 电量和充电状态的推送跟着更新() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        _ = try await 台.连上并握手([])
        let 之前 = try #require(设备.设备信息)
        #expect(之前.micBattery == 70)

        蓝牙.喂(造回包(0x01, 0x03, 载荷: [2, 9]))
        #expect(device_battery(设备) == 30)
        #expect(device_case(设备) == 100)
        #expect(台.有没有日志("电量推送：录音豆 30%，充电盒 100%"))
        // 一样的推送不重复记
        蓝牙.喂(造回包(0x01, 0x03, 载荷: [2, 9]))
        #expect(台.日志行().filter { $0.contains("电量推送") }.count == 1)
        蓝牙.喂(造回包(0x01, 0x04, 载荷: [1, 0]))
        #expect(设备.设备信息?.micCharging == true)
        #expect(台.有没有日志("充电状态推送：录音豆在充电，充电盒没在充电"))
    }
}

@Test @MainActor func 轮询平时一分钟一次，录音时五秒一次() async throws {
    try await 设备测试台.用 { 台 in
        let 蓝牙 = 台.蓝牙, 设备 = 台.设备
        _ = try await 台.连上并握手([])
        let 问过 = { 蓝牙.发出次数(0x01, 0x01) }
        #expect(问过() == 1)     // 握手那一次

        // 没在录：前 11 次都不问
        for _ in 0..<11 {
            await 台.走(5)
            await 几轮()
        }
        #expect(问过() == 1)

        // 第 12 次，整一分钟，问一次
        await 台.走(5)
        await 等到({ 问过() == 2 }, 说明: "一分钟的轮询")
        台.答掉欠的设备信息()

        // 在录音豆上按了键开始录：之后每 5 秒问一次
        蓝牙.喂(录音控制回包(1))
        蓝牙.喂(造回包(0x1A, 0x06, 载荷: le32(编号a)))
        #expect(设备.录音状态 == .录音中)
        var 预期 = 2
        for _ in 0..<3 {
            await 台.走(5)
            预期 += 1
            await 等到({ 问过() == 预期 }, 说明: "录音时的轮询")
            台.答掉欠的设备信息(录音中: true)
        }
        #expect(问过() == 5)
        #expect(设备.录音状态 == .录音中)
    }
}

@MainActor private func device_battery(_ 设备: 设备控制器) -> Int? { 设备.设备信息?.micBattery }
@MainActor private func device_case(_ 设备: 设备控制器) -> Int? { 设备.设备信息?.caseBattery }
