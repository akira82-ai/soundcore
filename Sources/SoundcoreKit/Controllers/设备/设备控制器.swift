import BeanKit
import Foundation
import Observation

/// 录音豆现在的录音状态。暂停不算结束：再开始会接着往同一条里录。
public enum 录音状态: Equatable, Sendable {
    case 没在录, 录音中, 暂停中
}

public enum 设备连接阶段: Equatable, Sendable {
    case 查找设备, 选择设备, 未找到设备
    case 首次配对不可用(找到的设备)
    case 正在回连, 已回连(识别码: String?), 回连失败
    case 蓝牙不可用(蓝牙状态)
}

/// 清单里的一条录音。
public struct 设备上的录音: Identifiable, Equatable, Sendable {
    public let 文件: RemoteFile
    public let 已下载: Bool
    /// 设备还在往这条里录：正在录，或者暂停了还没结束。这样的不能下载，也不能删。
    public let 没结束: Bool
    public var id: UInt32 { 文件.id }
    /// 开始录音的时刻。编号就是开始那一刻的 Unix 秒。
    public var 开始时间: Date? { 文件.startDate }
    /// 时长，秒。
    public var 时长: TimeInterval { 文件.duration }
}

/// 给界面看的设备概况。协议层的设备信息字段多，界面要的就这几样。
public struct 设备概况: Equatable, Sendable {
    public let 录音豆电量: Int
    public let 录音豆在充电: Bool
    public let 充电盒电量: Int
    public let 充电盒在充电: Bool
    /// 千字节。
    public let 已用KB: UInt32
    public let 共KB: UInt32
    public let 固件: String
    public let 充电盒固件: String

    init(_ 信息: DeviceInfo) {
        录音豆电量 = 信息.micBattery
        录音豆在充电 = 信息.micCharging
        充电盒电量 = 信息.caseBattery
        充电盒在充电 = 信息.caseCharging
        已用KB = 信息.usedKB
        共KB = 信息.totalKB
        固件 = 信息.firmware
        充电盒固件 = 信息.caseFirmware
    }
}

/// 一条录音下载到哪了。
public struct 下载进度: Equatable, Sendable {
    public let 编号: UInt32
    public let 已收: Int
    /// 设备说要传多少字节音频。设备没说时是 0。
    public let 预期: Int
    /// 0 到 1。预期未知时是 0。
    public var 比例: Double { 预期 > 0 ? min(1, Double(已收) / Double(预期)) : 0 }
}

/// 出了问题的事实，交给界面去说。控制器不写界面上的话。
public enum 设备问题: Error, Equatable, Sendable, CustomStringConvertible {
    case 没连上
    case 等不到回包(命令: String, 超时: Int)
    case 设备拒绝(命令: String, 状态: UInt8)
    case 没下载下来(编号: UInt32, 原因: String)
    case 录音豆没照做(命令: String, 原因: String)
    case 没删掉(编号: UInt32, 原因: String)
    case 台账存不进去(原因: String)

    public var description: String {
        switch self {
        case .没连上: "录音豆没连上"
        case .等不到回包(let 命令, let 超时): "\(命令) 等了 \(超时) 秒没有回包"
        case .设备拒绝(let 命令, let 状态): "\(命令) 被录音豆拒绝，状态 \(String(format: "0x%02X", 状态))"
        case .没下载下来(let 编号, let 原因): "录音 \(编号) 没下载下来：\(原因)"
        case .录音豆没照做(let 命令, let 原因): "录音豆没有照做「\(命令)」：\(原因)"
        case .没删掉(let 编号, let 原因): "录音豆没有删掉录音 \(编号)：\(原因)"
        case .台账存不进去(let 原因): "设备台账存不进去：\(原因)"
        }
    }
}

/// 管录音豆：连上它、跟它握手、控制录音、把录音同步下来。
/// 连接和同步的流程都在这里编排，不依赖界面；界面读它的状态、把操作转给它。
/// 蓝牙传输和协议在模型层，这里只做调度。
///
/// 发命令只有 `发` 一处，收帧只有 `收到包` 一处。每条命令自动记「调用、耗时、成败」，每个收到的帧自动走 `日志.收包`。
@MainActor @Observable
public final class 设备控制器 {
    // MARK: 给界面看的状态

    public internal(set) var 连接状态: 蓝牙状态 = .没连接
    /// 正在等上次那台设备出现。
    public internal(set) var 在等上次的设备 = false
    public internal(set) var 发现的设备: [找到的设备] = []
    public private(set) var 连接阶段: 设备连接阶段?
    public internal(set) var 设备名 = "录音豆"
    public internal(set) var 历史设备: [录音豆记录] = []
    public internal(set) var 当前设备标识: String?
    public internal(set) var 管理候选: [找到的设备] = []
    public internal(set) var 正在管理扫描 = false
    public internal(set) var 管理提示 = ""
    public internal(set) var 正在切换设备: String?
    public internal(set) var 管理连接错误: [String: String] = [:]
    var 管理会话新连接: Set<String> = []
    var 管理回连中 = false
    public var 切换受限: Bool { 正在传输录音 || 恢复锁定 }
    public var 当前设备显示名: String {
        历史设备.first { $0.id == 当前设备标识 }?.显示名 ?? 设备名
    }
    var 设备信息: DeviceInfo?
    public var 概况: 设备概况? { 设备信息.map(设备概况.init) }
    public internal(set) var 录音状态: 录音状态 = .没在录
    /// 设备眼里「当前」的那条录音：正在录，或者暂停了还没结束。0 表示没有。
    public internal(set) var 当前录音编号: UInt32 = 0
    /// 录音豆里的录音。连着、并且清单回来了才有。
    public internal(set) var 设备清单: [设备上的录音] = []
    public internal(set) var 正在列清单 = false
    public internal(set) var 密钥已就绪 = false
    public internal(set) var 下载中: 下载进度?
    public internal(set) var 同步序号 = 0
    public var 同步总数: Int { 同步序号 + 下载队列.count }
    public private(set) var 连接失败 = false
    public private(set) var 同步断开 = false
    public internal(set) var 下载队列: [UInt32] = []
    var 恢复锁定 = false
    var 正在传输录音: Bool { 正在下载 != nil || !正在存的.isEmpty || !下载队列.isEmpty }
    /// 上次在录音豆里、这次不在了的录音，本机删过的不算。一次连接报一次。
    public internal(set) var 不见的录音: [UInt32] = []
    /// 不见的里面，本机没下载过的有几条。
    public internal(set) var 不见的里没下载过的 = 0
    /// 最近出的一个问题，交给界面去说。同一条问题解决了（这条下载成功、删除成功、录音命令照做）就撤掉，不留过时的话。
    public internal(set) var 最近的问题: 设备问题?

    // MARK: 依赖

    @ObservationIgnored let 蓝牙: any 蓝牙传输
    @ObservationIgnored let 录音库: any 录音库
    @ObservationIgnored let 台账文件: URL
    @ObservationIgnored var 台账: 设备台账
    @ObservationIgnored var 当前台账文件: URL
    @ObservationIgnored var 当前台账可保存 = true
    @ObservationIgnored var 本批已加入数量 = 0
    @ObservationIgnored var 本批发现设备 = false
    @ObservationIgnored var 管理连接目标: UUID?
    @ObservationIgnored var 管理偏好: UserDefaults?
    @ObservationIgnored var 管理会话打开 = false
    @ObservationIgnored var 管理扫描计时: Task<Void, Never>?
    @ObservationIgnored var 切换计时: Task<Void, Never>?
    @ObservationIgnored let 日志: 日志入口
    @ObservationIgnored let 蓝牙日志: 日志入口
    @ObservationIgnored let 时钟: @Sendable () -> Date
    @ObservationIgnored let 等待: @Sendable (TimeInterval) async -> Void

    // MARK: 连接

    /// 主动断开过就不再自动回连，直到手动点了连接。
    @ObservationIgnored var 自动连接允许 = true
    @ObservationIgnored var 没连接计时: Task<Void, Never>?
    @ObservationIgnored var 等上次设备计时: Task<Void, Never>?
    @ObservationIgnored var 扫描计时: Task<Void, Never>?
    @ObservationIgnored var 握手任务: Task<Void, Never>?
    @ObservationIgnored var 轮询: Task<Void, Never>?

    // MARK: 握手和清单

    /// 每次连上都换一把。密钥协商的共享密钥从它来。
    @ObservationIgnored var 密钥 = CryptoSession()
    /// 连上后、或者一条录音录完后，要把设备上有、本机没有的下载下来。
    public private(set) var 自动同步开启: Bool
    @ObservationIgnored private let 同步偏好: UserDefaults?
    @ObservationIgnored var 自动下载编号: Set<UInt32> = []

    public func 设置自动同步(_ 开启: Bool) {
        guard 自动同步开启 != 开启 else { return }
        自动同步开启 = 开启
        同步偏好?.set(开启, forKey: "Soundcore.自动同步")
        日志.用户(开启 ? "开启自动同步" : "关闭自动同步")
        if 开启 {
            自动同步待办 = true
            尝试同步()
        } else {
            下载队列.removeAll { 自动下载编号.contains($0) }
            自动下载编号.removeAll()
        }
    }

    @ObservationIgnored var 自动同步待办 = false
    /// 这两份清单都只在一次连接里报一次。
    @ObservationIgnored var 要报不见了 = false
    @ObservationIgnored var 要报同步结果 = false
    /// 这次连接拿到过完整清单。同步要等它，不然清单还没回来就以为没有要下的。
    @ObservationIgnored var 列过清单 = false
    @ObservationIgnored var 清单要在下载后刷新 = false
    @ObservationIgnored var 清单页: [RemoteFile] = []
    @ObservationIgnored var 清单里的当前文件: UInt32 = 0
    /// 每要一份新清单就加一。旧的那份发现编号变了，就不再往下走。
    @ObservationIgnored var 清单令牌 = 0

    // MARK: 录音

    /// 这一段从什么时候开始录。暂停时是 nil。
    @ObservationIgnored var 录音开始于: Date?
    /// 已经录了多久，不含暂停的时间。
    @ObservationIgnored var 已累计: TimeInterval = 0
    /// 这次录音里在电脑上点的标记，各是相对开始录的秒数。
    @ObservationIgnored var 本次标记: [TimeInterval] = []
    /// 这次录音这边是从什么时候开始计时的。
    @ObservationIgnored var 本次起点: Date?
    /// 录完了、等这条录音下载下来再并进去的标记。
    @ObservationIgnored var 待并入的标记: [等并入的标记] = []
    /// 最后一次发录音命令的时刻。刚发完时到的设备信息可能是命令之前问的，那时的录音标志不作数。
    @ObservationIgnored var 最近发录音命令: Date?

    // MARK: 下载

    @ObservationIgnored var 正在下载: 一条下载?
    @ObservationIgnored var 看门狗: Task<Void, Never>?
    /// 排着的下载因为正在录音没开始。记一笔，免得每回到这里都记同一句话。
    @ObservationIgnored var 下载因录音停着 = false
    /// 蓝牙已经传完、正在往录音库里写的那些。写完之前索引里还没有它们，别当成没下载过的再下一遍。
    @ObservationIgnored var 正在存的: Set<UInt32> = []

    // MARK: 收发

    @ObservationIgnored var 等回包: [命令: [等待回包]] = [:]

    /// 时钟 和 等待 可以换：测试里用假时间，「等 30 秒」一推就过。
    /// 读不了设备台账就抛出来。
    public init(蓝牙: any 蓝牙传输, 录音库: any 录音库, 台账文件: URL, 日志器: 日志器 = .共享,
                同步偏好: UserDefaults? = nil,
                时钟: @escaping @Sendable () -> Date = { .now },
                等待: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) throws {
        self.同步偏好 = 同步偏好
        self.自动同步开启 = 同步偏好?.object(forKey: "Soundcore.自动同步") as? Bool ?? true
        self.蓝牙 = 蓝牙
        self.录音库 = 录音库
        self.台账文件 = 台账文件
        self.当前台账文件 = 台账文件
        self.台账 = try 设备台账(文件: 台账文件)
        self.日志 = 日志器.取名("设备控制器")
        self.蓝牙日志 = 日志器.取名("蓝牙")
        self.时钟 = 时钟
        self.等待 = 等待
        self.管理偏好 = 同步偏好
        try 载入历史设备()
        // 蓝牙传输的回调都在主线程上来，直接转回主 actor
        蓝牙.状态变了 = { [weak self] 状态 in MainActor.assumeIsolated { self?.连接变了(状态) } }
        蓝牙.找到了 = { [weak self] 设备们 in MainActor.assumeIsolated { self?.发现了(设备们) } }
        蓝牙.收到帧 = { [weak self] 包 in MainActor.assumeIsolated { self?.收到包(包) } }
        蓝牙.有话说 = { [weak self] 行 in MainActor.assumeIsolated { self?.蓝牙日志.调试(行) } }
    }

    public func 启动() {
        日志.常规("启动，\(蓝牙.有记住的设备 ? "记着上次的设备" : "没有记住的设备")")
        连接状态 = 蓝牙.连接状态
        蓝牙.启动()
        // 蓝牙上电很快时，启动那一刻读到的已经是「没连接」，之后状态不再变，就不会再有通知来找设备。这一步这里自己起
        if 连接状态 == .没连接 { 稍后再连() }
    }

    // MARK: 连接

    func 连接变了(_ 新: 蓝牙状态) {
        let 旧 = 连接状态
        guard 新 != 旧 else { return }
        if 新 == .已连上, let 目标 = 管理连接目标, 蓝牙.当前设备?.id != 目标 {
            结束管理切换("连接目标不匹配")
            蓝牙.断开(忘记设备: false)
            return
        }
        连接状态 = 新
        日志.常规("连接状态：\(旧.描述) → \(新.描述)")
        if 旧 == .已连上 {
            当前设备标识 = nil
            同步断开 = 自动连接允许 && (下载中 != nil || !下载队列.isEmpty)
            离开了就绪()
        }
        连接失败 = 旧 == .正在连接 && 新 == .没连接 && 自动连接允许
        if 新 == .已连上 { 同步断开 = false }
        switch 新 {
        case .已连上:
            管理回连中 = false
            在等上次的设备 = false
            停掉(&没连接计时)
            停掉(&等上次设备计时)
            停掉(&扫描计时)
            if 连接阶段 == .正在回连 {
                连接阶段 = .已回连(识别码: 蓝牙.上次设备识别码)
            }
            记录已连接设备()
            通道就绪()
        case .正在连接:
            if 正在切换设备 != nil { return }
            在等上次的设备 = 蓝牙.有记住的设备
            if case .蓝牙不可用 = 连接阶段, 在等上次的设备 { 连接阶段 = .正在回连 }
            if 在等上次的设备 {
                if 管理会话打开 { 管理回连中 = true }
                开始等上次的设备()
            }
        case .没连接:
            在等上次的设备 = false
            停掉(&等上次设备计时)
            if 连接阶段 == .正在回连, 连接失败 {
                连接阶段 = .回连失败
            }
            if 旧 == .正在连接, 正在切换设备 != nil { 结束管理切换("连接失败") }
            if 管理回连中 {
                管理回连中 = false
                管理扫描()
            }
            稍后再连()
        case .正在扫描:
            在等上次的设备 = false
            停掉(&没连接计时)
            停掉(&等上次设备计时)
            if 连接阶段 != nil { 开始扫描计时() }
        case .蓝牙没开, .没有蓝牙权限:
            管理回连中 = false
            if 正在切换设备 != nil { 结束管理切换(新.描述) }
            if 正在管理扫描 { 结束管理扫描(新.描述) }
            在等上次的设备 = false
            停掉(&没连接计时)
            停掉(&等上次设备计时)
            停掉(&扫描计时)
            if 连接阶段 != nil { 连接阶段 = .蓝牙不可用(新) }
        }
    }

    func 发现了(_ 设备们: [找到的设备]) {
        发现的设备 = 设备们.filter(\.是录音豆)
        if 正在管理扫描 { 更新管理候选(发现的设备) }
    }

    /// 没连上的 1.5 秒后，有记住的设备才尝试找回它。
    /// 隔一下是因为蓝牙刚就绪时，传输自己会先去找上次的设备，等它一步，别各找各的。
    func 稍后再连() {
        停掉(&没连接计时)
        guard 自动连接允许, !管理会话打开, 连接阶段 == nil, 蓝牙.有记住的设备 else { return }
        没连接计时 = Task { [weak self] in
            await self?.等待(1.5)
            guard let self, !Task.isCancelled, self.连接状态 == .没连接,
                  self.自动连接允许, !self.管理会话打开, self.连接阶段 == nil else { return }
            self.日志.常规("没连上，找回上次的设备")
            self.蓝牙.回连()
        }
    }

    /// 等上次的设备 30 秒还没出现：不等了，转成普通扫描，把找到的设备列出来让人点。
    func 开始等上次的设备() {
        停掉(&等上次设备计时)
        等上次设备计时 = Task { [weak self] in
            await self?.等待(30)
            guard let self, !Task.isCancelled, self.连接状态 == .正在连接, self.在等上次的设备 else { return }
            if self.管理回连中 {
                self.管理扫描()
            } else if self.连接阶段 == .正在回连 {
                self.日志.常规("等上次的设备 30 秒没出现，转普通扫描")
                self.查找附近设备()
            }
        }
    }

    private func 开始扫描计时() {
        连接阶段 = .查找设备
        停掉(&扫描计时)
        扫描计时 = Task { [weak self] in
            await self?.等待(4)
            guard let self, !Task.isCancelled, self.连接阶段 == .查找设备 else { return }
            let 数量 = self.发现的设备.count
            self.日志.常规("扫描结束，发现 \(数量) 台录音豆")
            self.连接阶段 = 数量 == 0 ? .未找到设备 : .选择设备
            self.蓝牙.停止扫描()
        }
    }

    public func 连接(_ 设备: 找到的设备) {
        guard 连接阶段 == .选择设备, 连接状态 == .没连接,
              let 目标 = 发现的设备.first(where: { $0.id == 设备.id }) else { return }
        日志.用户("连接 \(设备.名字)")
        guard 蓝牙.是上次的设备(目标) else {
            连接阶段 = .首次配对不可用(目标)
            日志.常规("首次连接需要充电仓按键配对")
            return
        }
        连接阶段 = .正在回连
        自动连接允许 = true
        蓝牙.连接(目标.id)
    }

    public func 返回设备列表() {
        guard case .首次配对不可用 = 连接阶段 else { return }
        连接阶段 = .选择设备
    }

    public func 关闭连接窗口() {
        停掉(&扫描计时)
        if 连接阶段 == .正在回连 {
            自动连接允许 = false
            蓝牙.断开(忘记设备: false)
        } else {
            蓝牙.停止扫描()
        }
        连接阶段 = nil
    }

    /// 主动断开：这次运行里不再自动连。上次那台还记着，下次启动照样自动连它。
    public func 断开() {
        日志.用户("断开连接")
        自动连接允许 = false
        停掉(&扫描计时)
        连接阶段 = nil
        蓝牙.断开(忘记设备: false)
    }

    public func 连接录音豆() {
        guard 连接状态 != .已连上 else { return }
        日志.用户("连接录音豆")
        自动连接允许 = true
        if 连接状态 == .蓝牙没开 || 连接状态 == .没有蓝牙权限 {
            连接阶段 = .蓝牙不可用(连接状态)
        } else if 蓝牙.有记住的设备 {
            连接阶段 = .正在回连
            if 连接状态 == .正在连接 {
                开始等上次的设备()
                return
            }
            蓝牙.回连()
        } else {
            查找附近设备()
        }
    }

    public func 重新扫描() {
        guard 连接状态 != .已连上 else { return }
        日志.用户("重新扫描")
        查找附近设备()
    }

    private func 查找附近设备() {
        连接阶段 = .查找设备
        发现的设备 = []
        if 连接状态 == .正在连接 { 蓝牙.断开(忘记设备: false) }
        if 连接状态 == .蓝牙没开 || 连接状态 == .没有蓝牙权限 {
            连接阶段 = .蓝牙不可用(连接状态)
            return
        }
        if 连接状态 == .正在扫描 { 蓝牙.停止扫描() }
        蓝牙.开始扫描()
    }

    func 通道就绪() {
        if 录音状态 != .没在录 { 结束计时() }
        密钥 = CryptoSession()
        自动同步待办 = true
        要报不见了 = true
        要报同步结果 = true
        列过清单 = false
        不见的录音 = []
        不见的里没下载过的 = 0
        if let 名 = 蓝牙.连上的名字, !名.isEmpty { 设备名 = 名 }
        日志.常规("通道就绪，开始握手")
        握手任务 = Task { [weak self] in await self?.握手() }
        开始轮询()
    }

    func 离开了就绪() {
        停掉(&握手任务)
        停掉(&轮询)
        停掉(&看门狗)
        清掉等着的回包()
        结束计时()
        下载队列.removeAll()
        自动下载编号.removeAll()
        同步序号 = 0
        下载因录音停着 = false
        if let 任务 = 正在下载 { 没下载下来(任务.编号, 原因: "连接断开，下载中断") }
        设备信息 = nil
        密钥已就绪 = false
        密钥 = CryptoSession()
        正在列清单 = false
        清单页 = []
        清单里的当前文件 = 0
        清单令牌 &+= 1
        设备清单 = []
        自动同步待办 = false
        要报不见了 = false
        要报同步结果 = false
        列过清单 = false
        清单要在下载后刷新 = false
        不见的录音 = []
        不见的里没下载过的 = 0
    }

    /// 停掉所有记着名字的后台任务，清掉等着的回包。测试收尾时用。
    func 关掉() {
        停掉(&握手任务)
        停掉(&轮询)
        停掉(&看门狗)
        停掉(&没连接计时)
        停掉(&等上次设备计时)
        停掉(&扫描计时)
        停掉(&管理扫描计时)
        停掉(&切换计时)
        清掉等着的回包()
    }

    private func 停掉(_ 任务: inout Task<Void, Never>?) {
        任务?.cancel()
        任务 = nil
    }
}
