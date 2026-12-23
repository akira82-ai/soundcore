import BeanKit
import Foundation

/// 蓝牙传输对外报的状态。数值照 BLEClient.Link 翻过来，名字用中文。
public enum 蓝牙状态: Equatable, Sendable {
    case 蓝牙没开, 没有蓝牙权限, 没连接, 正在扫描, 正在连接, 已连上

    init(_ link: BLEClient.Link) {
        switch link {
        case .off: self = .蓝牙没开
        case .unauthorized: self = .没有蓝牙权限
        case .idle: self = .没连接
        case .scanning: self = .正在扫描
        case .connecting: self = .正在连接
        case .ready: self = .已连上
        }
    }

    public var 描述: String {
        switch self {
        case .蓝牙没开: "蓝牙没打开"
        case .没有蓝牙权限: "没有蓝牙权限"
        case .没连接: "没连接"
        case .正在扫描: "正在扫描"
        case .正在连接: "正在连接"
        case .已连上: "已连上"
        }
    }
}

/// 扫描时看到的一台设备。
public struct 找到的设备: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let 名字: String
    public let 信号: Int
    /// 广播的厂商数据里带的 MAC。重启后系统给设备的标识可能变，认上次的设备靠它。
    public let MAC: String?
    public let 已绑定: Bool
    public let 是录音豆: Bool
    public let 来自系统已连接列表: Bool
    public var 识别码: String { Self.识别码(MAC: MAC, id: id.uuidString) ?? "" }

    static func 识别码(MAC: String?, id: String?) -> String? {
        (MAC ?? id)?.replacingOccurrences(of: ":", with: "").suffix(4).uppercased()
    }

    init(_ 设备: FoundDevice) {
        id = 设备.id
        名字 = 设备.name
        信号 = 设备.rssi
        MAC = 设备.mac
        已绑定 = 设备.bound
        是录音豆 = 设备.isBean
        来自系统已连接列表 = 设备.fromSystemConnection
    }
}

/// 设备控制器眼里的蓝牙传输：找设备、连接、收发完整的帧。连回上次那台、按 MAC 认设备，是传输自己的事。
/// 平时用系统蓝牙，测试里换成假的。
public protocol 蓝牙传输: AnyObject {
    var 连接状态: 蓝牙状态 { get }
    /// 有没有记住上次连过的设备。
    var 有记住的设备: Bool { get }
    var 上次设备识别码: String? { get }
    var 连上的名字: String? { get }
    var 当前设备: 找到的设备? { get }
    var 记住的设备: 找到的设备? { get }

    var 状态变了: (蓝牙状态) -> Void { get set }
    var 找到了: ([找到的设备]) -> Void { get set }
    var 收到帧: (Packet) -> Void { get set }
    /// 蓝牙这一层自己要说的话，一行一句。
    var 有话说: (String) -> Void { get set }

    func 启动()
    func 开始扫描()
    func 停止扫描()
    func 是上次的设备(_ 设备: 找到的设备) -> Bool
    func 连接(_ id: UUID)
    /// 把上次那台设备找回来。没记住就什么也不做。
    func 回连()
    /// 忘记设备 为真时，连记住的那台一起忘掉。
    func 断开(忘记设备: Bool)
    func 清除回连目标()
    func 发送(_ 帧: Data)
}

public extension 蓝牙传输 {
    var 当前设备: 找到的设备? { nil }
    var 记住的设备: 找到的设备? { nil }
    func 清除回连目标() {}
}
