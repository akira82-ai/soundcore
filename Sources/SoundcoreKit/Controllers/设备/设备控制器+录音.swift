import BeanKit
import Foundation

/// 录完了、等这条录音下载下来再并进去的标记。在电脑上点的标记只能记在这边，设备不知道它们。
struct 等并入的标记 {
    /// 这条录音这边是从什么时候开始计时的
    var 开始: Date
    /// 录音豆给的编号。录音豆没报编号时是 0，这时靠 开始 对着找。
    var 文件: UInt32
    var 标记: [TimeInterval]
}

extension 设备控制器 {
    // MARK: 界面上点的

    public var 可以开始录音: Bool { 连接状态 == .已连上 && 录音状态 == .没在录 }
    public var 可以暂停录音: Bool { 连接状态 == .已连上 && 录音状态 == .录音中 }
    public var 可以继续录音: Bool { 连接状态 == .已连上 && 录音状态 == .暂停中 }
    public var 可以结束录音: Bool { 连接状态 == .已连上 && 录音状态 != .没在录 }
    public var 可以标记重点: Bool { 连接状态 == .已连上 && 录音状态 == .录音中 }

    /// 这次录音里在电脑上记下的标记，各是相对开始录的秒数。
    public var 已记的标记: [TimeInterval] { 本次标记 }

    /// 已经录了多久，暂停的时间不算。计时从这边得知在录的那一刻起。
    public func 已录时长(at 时刻: Date? = nil) -> TimeInterval {
        let 现在 = 时刻 ?? 时钟()
        return 已累计 + (录音开始于.map { max(0, 现在.timeIntervalSince($0)) } ?? 0)
    }

    public func 开始录音() {
        发录音命令(Command.startRecording(), 名字: "开始录音", 能发: 可以开始录音) { [self] in 开始计时(接着录: false) }
    }

    public func 暂停录音() {
        发录音命令(Command.pauseRecording(), 名字: "暂停录音", 能发: 可以暂停录音) { [self] in 暂停计时() }
    }

    public func 继续录音() {
        发录音命令(Command.startRecording(), 名字: "继续录音", 能发: 可以继续录音) { [self] in 开始计时(接着录: true) }
    }

    public func 结束录音() {
        发录音命令(Command.stopRecording(), 名字: "结束录音", 能发: 可以结束录音, 乐观: { [self] in 结束计时() },
                   成功后: { [self] in
                       // 设备刚停下时要缓一下才列得准。隔一秒问一次状态，再隔一秒列清单；清单回来就把这条同步下来。
                       自动同步待办 = true
                       await 等待(1)
                       do { _ = try await 发(Command.deviceInfo(), 名字: "设备信息") } catch {}   // 问不到就靠清单
                       await 等待(1)
                       await 列清单()
                   })
    }

    /// 在现在这个时刻打一个重点标记。只记在这边，不发设备；这条录音下载下来时并进去。
    public func 标记重点() {
        日志.用户("标记重点")
        guard 可以标记重点 else { return }
        let 时刻 = 已录时长()
        // 按一下标记键，设备会连着标好几个切片；这边连点也一样，挨得太近的只留一个
        guard !本次标记.contains(where: { abs($0 - 时刻) < 2 }) else { return }
        本次标记.append(时刻)
        日志.常规("记下重点标记，\(String(format: "%.1f", 时刻)) 秒")
    }

    /// 发一条录音命令。先把状态照着乐观的结果切过去，界面不用等设备回话；回包不对或等不到，再改回来。
    /// 失败那一下 发 已经记过一行错误，这里只负责改回去。
    private func 发录音命令(_ 帧: Data, 名字: String, 能发: Bool, 乐观: () -> Void, 成功后: (() async -> Void)? = nil) {
        日志.用户(名字)
        guard 能发 else { return }
        let 快照 = 拍快照()
        最近发录音命令 = 时钟()
        乐观()
        Task { [weak self] in
            guard let self else { return }
            do { _ = try await self.发(帧, 名字: 名字) }
            catch {
                self.回到(快照)
                self.最近的问题 = .录音豆没照做(命令: 名字, 原因: "\(error)")
                return
            }
            // 录音豆这次照做了，之前报的「没照做」那句过时的话撤掉
            if case .录音豆没照做? = self.最近的问题 { self.最近的问题 = nil }
            await 成功后?()
        }
    }

    private func 拍快照() -> 录音状态快照 {
        录音状态快照(状态: 录音状态, 编号: 当前录音编号, 开始于: 录音开始于, 累计: 已累计,
                 标记: 本次标记, 起点: 本次起点, 待并入数: 待并入的标记.count)
    }

    private func 回到(_ 快照: 录音状态快照) {
        录音状态 = 快照.状态
        当前录音编号 = 快照.编号
        录音开始于 = 快照.开始于
        已累计 = 快照.累计
        本次标记 = 快照.标记
        本次起点 = 快照.起点
        if 待并入的标记.count > 快照.待并入数 { 待并入的标记.removeSubrange(快照.待并入数...) }
        日志.调试("录音状态改回 \(快照.状态)")
    }

    // MARK: 录音豆那边动的

    /// 没有等着的命令却收到 18 82，是录音豆上按的键。设备把操作回显在载荷里：1 开始，2 暂停，0 结束。
    /// 这边自己点的命令，状态已经先切过去了，走到这里什么也不用改。
    func 录音豆按键(_ 包: Packet) {
        guard 包.isSuccess, let 操作 = 包.payload.first else { return }
        switch 操作 {
        case 1:
            guard 录音状态 != .录音中 else { return }
            let 接着录 = 录音状态 == .暂停中 && 当前录音编号 != 0
            日志.常规("录音豆按键：开始录音（\(接着录 ? "接着录" : "新的一条")）\(当前录音的编号)")
            开始计时(接着录: 接着录)
        case 2:
            guard 录音状态 == .录音中 else { return }
            日志.常规("录音豆按键：暂停录音\(当前录音的编号)")
            暂停计时()
        case 0:
            guard 录音状态 != .没在录 else { return }
            日志.常规("录音豆按键：结束录音，录了 \(Int(已录时长())) 秒\(当前录音的编号)")
            结束计时()
            录音豆那边停了()
        default:
            break
        }
    }

    /// 设备主动报：开始录一条了。载荷前 4 字节是新文件的编号，编号就是开始录音那一刻的 Unix 秒。
    func 录音豆报来新文件(_ 包: Packet) {
        let b = Array(包.payload)
        guard b.count >= 4 else { return }
        let 编号 = UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
        guard 编号 != 0 else { return }
        if 录音状态 == .录音中 {
            // 这边点的开始：设备把这条的编号报来了
            if 当前录音编号 == 0 {
                当前录音编号 = 编号
                日志.常规("这条录音的编号 \(编号)")
            }
            return
        }
        let 接着录 = 录音状态 == .暂停中 && 当前录音编号 == 编号
        日志.常规("录音豆按键：开始录音（\(接着录 ? "接着录" : "新的一条")），编号 \(编号)")
        当前录音编号 = 编号
        开始计时(接着录: 接着录)
    }

    /// 设备信息的回包里带着「是否正在录音」，以它为准跟上。它是录音豆上按键的主要来路，也是轮询能发现的那条路。
    func 跟上录音标志(_ 在录: Bool) {
        if 在录 {
            guard 录音状态 != .录音中 else { return }
            // 连上时它已经在录（在外面按键录的），或者暂停后它自己又接着录了
            let 接着录 = 录音状态 == .暂停中 && 当前录音编号 != 0
            日志.常规("设备报来：正在录音（\(接着录 ? "接着录" : "这边第一次知道")）\(当前录音的编号)")
            开始计时(接着录: 接着录)
        } else if 录音状态 == .录音中 {
            // 这边没让它停，是它自己不录了。是暂停还是结束，等清单说话。
            日志.常规("设备报来：不在录了\(当前录音的编号)")
            暂停计时()
            录音豆那边停了()
        }
    }

    /// 录音豆那边不录了，不是这边点的。稍等一下再列清单：设备刚停下时，列表里那条的结束时间还没写好。
    func 录音豆那边停了() {
        自动同步待办 = true
        Task { [weak self] in
            await self?.等待(1.5)
            await self?.列清单()
        }
    }

    /// 日志里带上当前这条的编号；设备还没报编号时什么都不带。
    var 当前录音的编号: String { 当前录音编号 != 0 ? "，编号 \(当前录音编号)" : "" }

    // MARK: 计时

    /// 开始计时。接着录 是同一条暂停后再录，已录时长和标记都留着；新的一条清零。
    func 开始计时(接着录: Bool) {
        录音开始于 = 时钟()
        录音状态 = .录音中
        if 接着录 {
            if 本次起点 == nil { 本次起点 = 时钟() }
        } else {
            已累计 = 0
            本次标记 = []
            本次起点 = 时钟()
        }
    }

    func 暂停计时() {
        if let 起 = 录音开始于 { 已累计 += max(0, 时钟().timeIntervalSince(起)) }
        录音开始于 = nil
        录音状态 = .暂停中
    }

    /// 收尾：回到没在录。电脑上点的标记先存起来，等这条录音下载下来再并进去。
    func 结束计时() {
        if !本次标记.isEmpty {
            待并入的标记.append(等并入的标记(开始: 本次起点 ?? 时钟(), 文件: 当前录音编号, 标记: 本次标记))
        }
        录音开始于 = nil
        已累计 = 0
        本次标记 = []
        本次起点 = nil
        录音状态 = .没在录
        当前录音编号 = 0
    }

    /// 相隔不到两秒的算同一个：排好序，挨得太近的只留一个。时刻取整到毫秒。
    static func 合并标记(_ 时刻们: [TimeInterval]) -> [TimeInterval] {
        var 出: [TimeInterval] = []
        for t in 时刻们.sorted() where 出.last.map({ t - $0 >= 2 }) ?? true {
            出.append((t * 1000).rounded() / 1000)
        }
        return 出
    }
}

/// 发录音命令前的状态，命令没成时照它改回去。
private struct 录音状态快照 {
    let 状态: 录音状态
    let 编号: UInt32
    let 开始于: Date?
    let 累计: TimeInterval
    let 标记: [TimeInterval]
    let 起点: Date?
    let 待并入数: Int
}
