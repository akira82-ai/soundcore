import BeanKit
import Foundation

/// 一条命令，也是它回包的 (type, id)。
struct 命令: Hashable {
    let type: UInt8
    let id: UInt8
}

/// 一条发出去、还没等到回包的命令。了结 只生效一次：回包、超时、断开，谁先到算谁。
@MainActor final class 等待回包 {
    private var 续: CheckedContinuation<Packet, any Error>?

    func 接上(_ 续: CheckedContinuation<Packet, any Error>) { self.续 = 续 }
    var 还在等: Bool { 续 != nil }

    func 了结(_ 结果: Result<Packet, any Error>) {
        guard let 续 else { return }
        self.续 = nil
        续.resume(with: 结果)
    }
}

extension 设备控制器 {
    /// 普通命令等回包的秒数。清单每页等 8 秒，要文件等 10 秒。
    static let 普通超时: TimeInterval = 5
    static let 清单超时: TimeInterval = 8
    static let 文件超时: TimeInterval = 10

    // MARK: 发

    /// 发一条命令，等它的回包。
    /// 控制器里只有这里调 蓝牙.发送、只有这里记 发包。每条命令都包在 记接口调用 里，
    /// 「调了什么、耗时多久、结果如何」自动记全，没有哪条命令能绕过去。
    /// 设备回的不是成功状态、超时没等到、中途断开，都抛出来。
    func 发(_ 帧: Data, 名字: String, 超时: TimeInterval = 设备控制器.普通超时) async throws -> Packet {
        guard 连接状态 == .已连上 else { throw 设备问题.没连上 }
        try Task.checkCancellation()
        let 命令 = SoundcoreKit.命令(type: 帧[帧.startIndex + 5], id: 帧[帧.startIndex + 6])
        return try await 日志.记接口调用(名字) { [self] in
            let 等 = 等待回包()
            等回包[命令, default: []].append(等)
            计时(等, 命令: 命令, 名字: 名字, 超时: 超时)
            let 包 = try await withCheckedThrowingContinuation { 续 in
                等.接上(续)
                蓝牙日志.发包(帧)
                蓝牙.发送(帧)
            }
            guard 包.isSuccess else { throw 设备问题.设备拒绝(命令: 名字, 状态: 包.status) }
            return 包
        }
    }

    /// 超时了还没等到回包，就按失败结掉。
    private func 计时(_ 等: 等待回包, 命令: 命令, 名字: String, 超时: TimeInterval) {
        Task { [weak self] in
            await self?.等待(超时)
            guard let self, 等.还在等 else { return }
            self.了结(等, 命令: 命令, 结果: .failure(设备问题.等不到回包(命令: 名字, 超时: Int(超时))))
        }
    }

    func 了结(_ 等: 等待回包, 命令: 命令, 结果: Result<Packet, any Error>) {
        if var 队 = 等回包[命令] {
            队.removeAll { $0 === 等 }
            等回包[命令] = 队.isEmpty ? nil : 队
        }
        等.了结(结果)
    }

    /// 断开时把所有等着的命令都按失败结掉，别让它们挂到超时。
    func 清掉等着的回包() {
        let 全部 = 等回包.values.flatMap { $0 }
        等回包.removeAll()
        for 等 in 全部 { 等.了结(.failure(设备问题.没连上)) }
    }

    // MARK: 收

    /// 收到一个完整的帧。控制器里只有这里处理进来的帧。
    func 收到包(_ 包: Packet) {
        if 是切片(包) { 记切片进度(包) }
        else { 蓝牙日志.收包(包) }
        对上等着的回包(包)
        分发(包)
    }

    private func 是切片(_ 包: Packet) -> Bool {
        包.matches(0x1A, 0x08) || 包.matches(0x1A, 0x12)
    }

    private func 对上等着的回包(_ 包: Packet) {
        var 键 = [SoundcoreKit.命令(type: 包.type, id: 包.id)]
        // 设备也可能回旧格式的清单页（1A 0E），让它对上 1B 0E 的请求
        if 包.matches(0x1A, 0x0E) { 键.append(SoundcoreKit.命令(type: 0x1B, id: 0x0E)) }
        for 命令 in 键 {
            guard let 下标 = 等回包[命令]?.firstIndex(where: { $0.还在等 }) else { continue }
            let 等 = 等回包[命令]!.remove(at: 下标)
            if 等回包[命令]!.isEmpty { 等回包[命令] = nil }
            等.了结(.success(包))
            return
        }
    }

    private func 分发(_ 包: Packet) {
        switch (包.type, 包.id) {
        case (0x01, 0x01): 收到设备信息(包)
        case (0x01, 0x03): 收到电量(包)
        case (0x01, 0x04): 收到充电状态(包)
        case (0x18, 0x82): 录音豆按键(包)
        case (0x1A, 0x06): 录音豆报来新文件(包)
        case (0x2E, 0x01): 收到密钥协商回包(包)
        case (0x1A, 0x07): 收到文件头(包)
        case (0x1A, 0x08), (0x1A, 0x12): 收到切片(包)
        case (0x1A, 0x0A): 设备说传完了(包)
        case (0x1B, 0x0E), (0x1A, 0x0E): break      // 清单页交给 列清单 自己处理
        case (0x01, 0xA6), (0x1A, 0x10): break      // 只是对上了回包，没有别的意思
        default:
            蓝牙日志.调试("这一帧不认识，不处理")
        }
    }

    // MARK: 握手和轮询

    /// 连上后依次发设备信息、对时、密钥协商，最后要清单。每步等到回包再发下一步。
    /// 设备处理命令需要一点间隔，步与步之间隔多久照豆仓。哪一步没等到回包也照常往下走，和豆仓一样。
    func 握手() async {
        // 每一步失败都由 发 记过一行错误，这里不用再记
        do { _ = try await 发(Command.deviceInfo(), 名字: "设备信息") } catch {}
        await 等待(0.4)
        guard 连接状态 == .已连上, !Task.isCancelled else { return }
        do { _ = try await 发(Command.syncTime(时钟(), timeZone: .current), 名字: "对时") } catch {}
        await 等待(0.3)
        guard 连接状态 == .已连上, !Task.isCancelled else { return }
        // 回包内容由 收到密钥协商回包 处理。协商不成时下载会失败，这里不拦。
        do { _ = try await 发(Command.keyExchange(publicKey: 密钥.publicKey), 名字: "密钥协商") } catch {}
        await 等待(0.4)
        guard 连接状态 == .已连上, !Task.isCancelled else { return }
        await 列清单()
    }

    /// 平时一分钟问一次设备信息；录音的时候五秒问一次，这样在录音豆上按键停下，这边很快就知道。
    /// 下载的时候不问，别抢设备的蓝牙。
    func 开始轮询() {
        轮询 = Task { [weak self] in
            var 第几次 = 0
            while !Task.isCancelled {
                await self?.等待(5)
                guard let self, !Task.isCancelled, self.连接状态 == .已连上, self.正在下载 == nil else { continue }
                第几次 += 1
                guard 第几次 % 12 == 0 || self.录音状态 == .录音中 else { continue }
                // 问不到就算了，发 那边记过一行错误
                do { _ = try await self.发(Command.deviceInfo(), 名字: "设备信息") } catch {}
            }
        }
    }

    func 收到设备信息(_ 包: Packet) {
        // 状态不是成功的回包不采用，内容不作数。发 那边已经按失败记了一行
        guard 包.isSuccess, let 信息 = DeviceInfo(packet: 包) else {
            日志.错误("设备信息的回包认不出来，长度 \(包.raw.count) 字节")
            return
        }
        let 旧 = 设备信息
        设备信息 = 信息
        if 旧?.micBattery != 信息.micBattery || 旧?.micCharging != 信息.micCharging || 旧?.firmware != 信息.firmware {
            日志.常规("设备信息：电量 \(信息.micBattery)%\(信息.micCharging ? "，充电中" : "")，"
                      + "存储 已用 \(信息.usedKB / 1024) 兆 / 共 \(信息.totalKB / 1024) 兆，固件 \(信息.firmware)")
        }
        // 刚发过录音命令，这时到的设备信息可能是命令之前问的，它的录音标志不作数
        if let 发出 = 最近发录音命令, 时钟().timeIntervalSince(发出) < 3 { return }
        跟上录音标志(信息.recording)
    }

    /// 设备主动推的电量：录音豆、充电盒各一个档位。
    func 收到电量(_ 包: Packet) {
        let b = Array(包.payload)
        guard b.count >= 2 else { return }
        let 新 = DeviceInfo.batteryPercent(b[0])
        let 盒 = DeviceInfo.batteryPercent(b[1])
        guard 新 != 设备信息?.micBattery || 盒 != 设备信息?.caseBattery else { return }
        设备信息?.micBattery = 新
        设备信息?.caseBattery = 盒
        日志.常规("电量推送：录音豆 \(新)%，充电盒 \(盒)%")
    }

    /// 设备主动推的充电状态：录音豆、充电盒各一个字节。
    func 收到充电状态(_ 包: Packet) {
        let b = Array(包.payload)
        guard b.count >= 2 else { return }
        let 在充 = b[0] == 1
        let 盒在充 = b[1] == 1
        guard 在充 != 设备信息?.micCharging || 盒在充 != 设备信息?.caseCharging else { return }
        设备信息?.micCharging = 在充
        设备信息?.caseCharging = 盒在充
        日志.常规("充电状态推送：录音豆\(在充 ? "在充电" : "没在充电")，充电盒\(盒在充 ? "在充电" : "没在充电")")
    }

    func 收到密钥协商回包(_ 包: Packet) {
        密钥已就绪 = 密钥.completeHandshake(包)
        // 回包的后半段是共享密钥，收包 那里已经只记了长度，这里也不碰它的内容
        日志.常规(密钥已就绪 ? "密钥协商成功" : "密钥协商失败：两边算出的共享密钥对不上")
        尝试同步()
    }
}
