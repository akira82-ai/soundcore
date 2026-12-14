import BeanKit
import Foundation

/// 拿 BLEClient 当蓝牙传输。BLEClient 是拉进来的代码，保持原样，这里只做转接。
final class 系统蓝牙传输: 蓝牙传输 {
    private let 客户端 = BLEClient()

    var 状态变了: (蓝牙状态) -> Void = { _ in }
    var 找到了: ([找到的设备]) -> Void = { _ in }
    var 收到帧: (Packet) -> Void = { _ in }
    var 有话说: (String) -> Void = { _ in }

    init() {
        客户端.onLink = { [weak self] 状态 in self?.状态变了(蓝牙状态(状态)) }
        客户端.onFound = { [weak self] 设备们 in self?.找到了(设备们.map(找到的设备.init)) }
        客户端.onPacket = { [weak self] 包 in self?.收到帧(包) }
        // BLEClient 发帧时也会交出来一行整帧十六进制。发帧统一由设备控制器记，那边带脱敏，
        // 所以「→」开头的行不转过去，免得开热点的帧把密码带出来。
        客户端.onLog = { [weak self] 行 in
            guard !行.hasPrefix("→ ") else { return }
            self?.有话说(行)
        }
    }

    var 连接状态: 蓝牙状态 { 蓝牙状态(客户端.link) }
    var 有记住的设备: Bool { 客户端.hasRememberedDevice }
    var 连上的名字: String? { 客户端.connectedName }

    func 启动() { 客户端.start() }
    func 开始扫描() { 客户端.scan() }
    func 连接(_ id: UUID) { 客户端.connect(id) }
    func 回连() { 客户端.reconnect() }
    func 断开(忘记设备: Bool) { 客户端.disconnect(forget: 忘记设备) }
    func 发送(_ 帧: Data) { 客户端.send(帧) }
}

/// 真蓝牙，给 App 建设备控制器时用。
public func 系统蓝牙() -> any 蓝牙传输 { 系统蓝牙传输() }
