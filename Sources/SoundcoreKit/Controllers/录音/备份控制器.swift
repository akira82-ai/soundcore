import Foundation
import Observation

@MainActor @Observable
package final class 备份控制器 {
    package struct 配置: Equatable {
        package var 目录 = ""
        package var 自动 = false
        package var 小时 = 2
        package var 分钟 = 0

        package init() {}
    }

    package enum 状态 {
        case 空闲
        case 进行中(自动: Bool, 进度: Double)
        case 成功(自动: Bool)
        case 失败(String)
    }

    private(set) package var 当前配置 = 配置()
    private(set) package var 当前状态 = 状态.空闲
    private(set) package var 上次成功: Date?

    private let 应用目录: URL
    private let 库: 本机录音库
    private let 偏好: UserDefaults
    private let 偏好键 = "本地录音库备份"
    private var 已处理计划截至: Date?
    @ObservationIgnored private var 定时任务: Task<Void, Never>?

    package init(录音库: 本机录音库, 应用目录: URL, 偏好: UserDefaults = .standard) {
        self.库 = 录音库
        self.应用目录 = 应用目录
        self.偏好 = 偏好
        if let 保存值 = 偏好.dictionary(forKey: 偏好键) {
            当前配置.目录 = 保存值["目录"] as? String ?? ""
            当前配置.自动 = 保存值["自动"] as? Bool ?? false
            当前配置.小时 = 保存值["小时"] as? Int ?? 2
            当前配置.分钟 = 保存值["分钟"] as? Int ?? 0
            已处理计划截至 = 保存值["已处理计划截至"] as? Date
            上次成功 = 保存值["上次成功"] as? Date
        }
    }

    package var 正在备份: Bool {
        if case .进行中 = 当前状态 { return true }
        return false
    }

    package func 启动调度() {
        guard 定时任务 == nil else { return }
        定时任务 = Task { [weak self] in
            while !Task.isCancelled {
                self?.检查每日计划()
                // 用墙钟检查计划。系统休眠、时区或时间变化后按当前当地时间重算。
                do { try await Task.sleep(for: .seconds(10)) }
                catch { return }
            }
        }
    }

    deinit { 定时任务?.cancel() }

    package func 保存(_ 新配置: 配置) throws {
        let 路径 = (新配置.目录.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard 路径.hasPrefix("/") else { throw 备份错误(说明: "请选择目录，或输入完整的本地备份文件夹路径。") }
        guard (0...23).contains(新配置.小时), (0...59).contains(新配置.分钟) else {
            throw 备份错误(说明: "请输入有效的每日备份时间。")
        }
        let 目标 = try 录音库备份.检查目标(URL(fileURLWithPath: 路径), 应用目录: 应用目录)
        if 新配置.自动 && (!当前配置.自动 || 新配置.小时 != 当前配置.小时 || 新配置.分钟 != 当前配置.分钟) {
            已处理计划截至 = .now
        }
        当前配置 = 新配置
        当前配置.目录 = 目标.path
        写入偏好()
    }

    package func 立即备份() { 开始备份(计划: nil) }

    package func 检查每日计划(现在: Date = .now) {
        guard 当前配置.自动, !正在备份, !当前配置.目录.isEmpty,
              let 截至 = 已处理计划截至,
              let 最近 = Self.最近应执行时间(现在: 现在, 配置: 当前配置, 日历: .autoupdatingCurrent),
              最近 > 截至 else { return }
        开始备份(计划: 最近)
    }

    static func 最近应执行时间(现在: Date, 配置: 配置, 日历: Calendar) -> Date? {
        let 条件 = DateComponents(hour: 配置.小时, minute: 配置.分钟, second: 0)
        let 日首 = 日历.startOfDay(for: 现在)
        let 今天 = 日历.nextDate(after: 日首.addingTimeInterval(-1), matching: 条件,
                                matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        if let 今天, 今天 <= 现在 { return 今天 }
        guard let 昨日 = 日历.date(byAdding: .day, value: -1, to: 日首) else { return nil }
        return 日历.nextDate(after: 日历.startOfDay(for: 昨日).addingTimeInterval(-1), matching: 条件,
                            matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    private func 开始备份(计划: Date?) {
        guard !正在备份, !当前配置.目录.isEmpty else { return }
        let 自动 = 计划 != nil
        let 目标 = URL(fileURLWithPath: 当前配置.目录, isDirectory: true)
        let 应用目录 = self.应用目录
        当前状态 = .进行中(自动: 自动, 进度: 0)
        Task {
            defer { 写入偏好() }
            if let 计划 { 已处理计划截至 = 计划 }
            do {
                // 先在主线程固定源库视图，再在后台复制和校验。
                let 目标 = try 录音库备份.检查目标(目标, 应用目录: 应用目录)
                let 快照 = try 库.备份快照(应用目录: 应用目录, 时间: .now)
                let _ = try await Task.detached(priority: .utility) { [weak self] in
                    try await 快照.写入(目标: 目标) { [weak self] 进度 in
                        await self?.更新进度(自动: 自动, 进度: 进度)
                    }
                }.value
                上次成功 = .now
                当前状态 = .成功(自动: 自动)
            } catch {
                当前状态 = .失败(error.localizedDescription)
            }
        }
    }

    private func 更新进度(自动: Bool, 进度: Double) {
        当前状态 = .进行中(自动: 自动, 进度: 进度)
    }

    private func 写入偏好() {
        var 值: [String: Any] = [
            "目录": 当前配置.目录, "自动": 当前配置.自动, "小时": 当前配置.小时, "分钟": 当前配置.分钟
        ]
        值["已处理计划截至"] = 已处理计划截至
        值["上次成功"] = 上次成功
        偏好.set(值, forKey: 偏好键)
    }
}
