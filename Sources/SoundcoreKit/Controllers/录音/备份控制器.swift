import Foundation
import Observation

@MainActor @Observable
package final class 备份控制器 {
    package struct 配置: Equatable {
        package var 目录 = ""
        package var 自动 = false
        package var 小时 = 2
        package var 分钟 = 0
        package var 保留份数: Int? = 5
        package var 不备份原始音频 = false

        package init() {}
    }

    package enum 状态 {
        case 空闲
        case 进行中(自动: Bool, 进度: Double)
        case 成功(自动: Bool, 无原始音频: Bool, 清理提示: String?)
        case 失败(String)
    }

    private(set) package var 当前配置 = 配置()
    private(set) package var 当前状态 = 状态.空闲
    private(set) package var 上次成功: Date?
    private(set) package var 恢复进度: Double?
    private(set) package var 库版本 = 0
    private(set) package var 恢复锁定 = false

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
            if let 份数 = 保存值["保留份数"] as? Int, 份数 >= 0 {
                当前配置.保留份数 = 份数 == 0 ? nil : 份数
            }
            当前配置.不备份原始音频 = 保存值["不备份原始音频"] as? Bool ?? false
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
        if let 份数 = 新配置.保留份数, 份数 < 1 {
            throw 备份错误(说明: "请输入大于 0 的保留份数，或留空以保留全部。")
        }
        let 目标 = try 录音库备份.检查目标(URL(fileURLWithPath: 路径), 应用目录: 应用目录)
        if 新配置.自动 && (!当前配置.自动 || 新配置.小时 != 当前配置.小时 || 新配置.分钟 != 当前配置.分钟) {
            已处理计划截至 = .now
        }
        当前配置 = 新配置
        当前配置.目录 = 目标.path
        写入偏好()
    }

    package static func 处理上次恢复(应用目录: URL) throws {
        try 录音库恢复(应用目录: 应用目录).收尾()
    }

    package func 列出可恢复备份() async throws -> [可恢复备份] {
        guard !当前配置.目录.isEmpty else { throw 备份错误(说明: "请先在本地备份面板配置备份文件夹。") }
        let 目录 = URL(fileURLWithPath: 当前配置.目录, isDirectory: true)
        let 应用目录 = self.应用目录
        return try await Task.detached(priority: .utility) {
            do {
                let 目标 = try 录音库备份.检查目标(目录, 应用目录: 应用目录)
                return try 录音库恢复.列出(目标)
            } catch {
                throw 备份错误(说明: "备份文件夹不可用：\(error.localizedDescription)")
            }
        }.value
    }

    package func 恢复(_ 选择: 可恢复备份, 转录: 转录控制器, 整理: 整理控制器, 设备: 设备控制器) async throws {
        guard 选择.错误 == nil else { throw 备份错误(说明: "请另选一份可用的备份。") }
        guard !恢复锁定, !正在备份, !库.正在存录音, !设备.正在传输录音,
              !转录.正在写内容, !整理.正在写内容 else {
            throw 备份错误(说明: "请等录音同步、备份或内容处理结束后再恢复。")
        }
        let 恢复 = 录音库恢复(应用目录: 应用目录)
        恢复锁定 = true
        库.恢复锁定 = true
        转录.恢复锁定 = true
        整理.恢复锁定 = true
        设备.恢复锁定 = true
        恢复进度 = 0
        var 回滚失败 = false
        defer {
            恢复进度 = nil
            if !回滚失败 {
                恢复锁定 = false
                库.恢复锁定 = false
                转录.恢复锁定 = false
                整理.恢复锁定 = false
                设备.恢复锁定 = false
            }
        }
        do {
            try await Task.detached(priority: .utility) { [weak self] in
                try await 恢复.暂存(选择) { [weak self] 进度 in
                    await self?.更新恢复进度(进度)
                }
            }.value
            let 新录音 = try 本机录音库(目录: 恢复.新库.appendingPathComponent("录音"))
            let 新转录 = try 转录控制器(目录: 恢复.新库.appendingPathComponent("文字稿"))
            let 新整理 = try 整理控制器(目录: 恢复.新库.appendingPathComponent("整理"))
            try 恢复.切换()
            库.载入恢复库(新录音)
            转录.载入恢复库(新转录)
            整理.载入恢复库(新整理)
            设备.刷新恢复后的下载状态()
            库版本 += 1
        } catch {
            do { try 恢复.收尾() }
            catch {
                回滚失败 = true
                throw 备份错误(说明: "恢复中断，自动回滚未完成。请重新打开声笺以继续回滚：\(error.localizedDescription)")
            }
            throw error
        }
        // 已提交的数据已经生效。暂存清理失败时，下次启动继续收尾。
        do { try 恢复.收尾() }
        catch { NSLog("录音库恢复已提交，收尾失败：%@", error.localizedDescription) }
    }

    private func 更新恢复进度(_ 进度: Double) {
        恢复进度 = 进度
    }

    package func 立即备份(不备份原始音频: Bool) {
        开始备份(计划: nil, 不备份原始音频: 不备份原始音频)
    }

    package func 检查每日计划(现在: Date = .now) {
        guard 当前配置.自动, !正在备份, !当前配置.目录.isEmpty,
              let 截至 = 已处理计划截至,
              let 最近 = Self.最近应执行时间(现在: 现在, 配置: 当前配置, 日历: .autoupdatingCurrent),
              最近 > 截至 else { return }
        开始备份(计划: 最近, 不备份原始音频: 当前配置.不备份原始音频)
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

    private func 开始备份(计划: Date?, 不备份原始音频: Bool) {
        guard !恢复锁定, !正在备份, !当前配置.目录.isEmpty else { return }
        let 自动 = 计划 != nil
        let 配置 = 当前配置
        let 目标 = URL(fileURLWithPath: 配置.目录, isDirectory: true)
        let 应用目录 = self.应用目录
        当前状态 = .进行中(自动: 自动, 进度: 0)
        Task {
            defer { 写入偏好() }
            if let 计划 { 已处理计划截至 = 计划 }
            do {
                // 先在主线程固定源库视图，再在后台复制和校验。
                let 目标 = try 录音库备份.检查目标(目标, 应用目录: 应用目录)
                let 快照 = try 库.备份快照(应用目录: 应用目录, 时间: .now, 包含原始音频: !不备份原始音频)
                let 清理提示: String? = try await Task.detached(priority: .utility) { [weak self] in
                    let 新备份 = try await 快照.写入(目标: 目标) { [weak self] 进度 in
                        await self?.更新进度(自动: 自动, 进度: 进度)
                    }
                    if let 保留份数 = 配置.保留份数 {
                        do { try 录音库备份.移走超额备份(目标: 目标, 保留份数: 保留份数, 新备份: 新备份) }
                        catch { return "部分旧备份未移到废纸篓：\(error.localizedDescription)" }
                    }
                    return nil
                }.value
                上次成功 = .now
                当前状态 = .成功(自动: 自动, 无原始音频: !快照.包含原始音频, 清理提示: 清理提示)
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
            "目录": 当前配置.目录, "自动": 当前配置.自动, "小时": 当前配置.小时, "分钟": 当前配置.分钟,
            "保留份数": 当前配置.保留份数 ?? 0, "不备份原始音频": 当前配置.不备份原始音频
        ]
        值["已处理计划截至"] = 已处理计划截至
        值["上次成功"] = 上次成功
        偏好.set(值, forKey: 偏好键)
    }
}
