import BeanKit
import Foundation

/// 将 BLEClient 的状态、扫描结果和操作接到设备控制器。
final class 系统蓝牙传输: 蓝牙传输 {
    private let 客户端: BLEClient

    var 状态变了: (蓝牙状态) -> Void = { _ in }
    var 找到了: ([找到的设备]) -> Void = { _ in }
    var 收到帧: (Packet) -> Void = { _ in }
    var 有话说: (String) -> Void = { _ in }

    init(偏好: UserDefaults?, 记录蓝牙通知: Bool) {
        客户端 = BLEClient(preferences: 偏好, logNotifications: 记录蓝牙通知)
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
    var 上次设备识别码: String? { 找到的设备.识别码(MAC: 客户端.rememberedMAC, id: 客户端.rememberedID) }
    var 连上的名字: String? { 客户端.connectedName }
    var 当前设备: 找到的设备? { 客户端.connectedDevice.map(找到的设备.init) }
    var 记住的设备: 找到的设备? {
        guard let 文字 = 客户端.rememberedID, let id = UUID(uuidString: 文字) else { return nil }
        return 找到的设备(FoundDevice(id: id, name: "soundcore Work", rssi: 0,
                                mac: 客户端.rememberedMAC, bound: true, isBean: true))
    }

    func 启动() { 客户端.start() }
    func 开始扫描() { 客户端.scan() }
    func 停止扫描() { 客户端.stopScan() }
    func 是上次的设备(_ 设备: 找到的设备) -> Bool {
        客户端.isRemembered(id: 设备.id, mac: 设备.MAC)
    }
    func 连接(_ id: UUID) { 客户端.connect(id) }
    func 回连() { 客户端.reconnect() }
    func 断开(忘记设备: Bool) { 客户端.disconnect(forget: 忘记设备) }
    func 清除回连目标() { 客户端.forgetRememberedDevice() }
    func 发送(_ 帧: Data) { 客户端.send(帧) }
}

/// 真蓝牙，给 App 建设备控制器时用。
public func 系统蓝牙(记住设备: Bool = true, 记录蓝牙通知: Bool = false) -> any 蓝牙传输 {
    系统蓝牙传输(偏好: 记住设备 ? .standard : nil, 记录蓝牙通知: 记录蓝牙通知)
}
