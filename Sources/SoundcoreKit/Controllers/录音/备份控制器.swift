import Foundation
import Observation

@MainActor @Observable
package final class 备份控制器 {
    package enum 频次: Int, CaseIterable {
        case 每天 = 1
        case 每周 = 7
        case 每三十天 = 30

        package var 标题: String {
            switch self {
            case .每天: "每天"
            case .每周: "每 7 天"
            case .每三十天: "每 30 天"
            }
        }
    }

    package struct 配置: Equatable {
        package var 目录 = ""
        package var 自动 = false
        package var 频次: 备份控制器.频次 = .每天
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
    private var 计划起算日: Date?
    private var 已处理计划日期: Date?
    private var 计划版本 = UUID()
    private var 待核对计划: 自动执行?

    private struct 自动执行: Codable {
        let 版本: UUID
        let 日期: Date
        let 时间: Date
        let 位置: 录音库备份.发布位置
    }
    @ObservationIgnored private var 定时任务: Task<Void, Never>?

    package init(录音库: 本机录音库, 应用目录: URL, 偏好: UserDefaults = .standard) {
        self.库 = 录音库
        self.应用目录 = 应用目录
        self.偏好 = 偏好
        if let 保存值 = 偏好.dictionary(forKey: 偏好键) {
            当前配置.目录 = 保存值["目录"] as? String ?? ""
            当前配置.自动 = 保存值["自动"] as? Bool ?? false
            if let 天数 = 保存值["频次"] as? Int, let 频次 = 频次(rawValue: 天数) {
                当前配置.频次 = 频次
            }
            当前配置.小时 = 保存值["小时"] as? Int ?? 2
            当前配置.分钟 = 保存值["分钟"] as? Int ?? 0
            if let 份数 = 保存值["保留份数"] as? Int, 份数 >= 0 {
                当前配置.保留份数 = 份数 == 0 ? nil : 份数
            }
            当前配置.不备份原始音频 = 保存值["不备份原始音频"] as? Bool ?? false
            已处理计划截至 = 保存值["已处理计划截至"] as? Date
            计划起算日 = 保存值["计划起算日"] as? Date
            已处理计划日期 = 保存值["已处理计划日期"] as? Date
            上次成功 = 保存值["上次成功"] as? Date
            if let 标识 = 保存值["计划版本"] as? String, let 版本 = UUID(uuidString: 标识) {
                计划版本 = 版本
            }
            if let 记录 = 保存值["待核对计划"] as? Data {
                do { 待核对计划 = try PropertyListDecoder().decode(自动执行.self, from: 记录) }
                catch { 当前状态 = .失败("无法读取上次自动备份记录：\(error.localizedDescription)") }
            }
            if 当前配置.自动 && 已处理计划截至 == nil {
                已处理计划截至 = .now
                写入偏好()
            }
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
                self?.检查自动计划()
                // 用墙钟检查计划。系统休眠、时区或时间变化后按当前当地时间重算。
                do { try await Task.sleep(for: .seconds(10)) }
                catch { return }
            }
        }
    }

    deinit { 定时任务?.cancel() }

    package func 保存(_ 新配置: 配置, 现在: Date = .now, 日历: Calendar = 本地日历) throws {
        let 路径 = (新配置.目录.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard 路径.hasPrefix("/") else { throw 备份错误(说明: "请选择目录，或输入完整的本地备份文件夹路径。") }
        guard (0...23).contains(新配置.小时), (0...59).contains(新配置.分钟) else {
            throw 备份错误(说明: "请输入有效的备份时间。")
        }
        if let 份数 = 新配置.保留份数, 份数 < 1 {
            throw 备份错误(说明: "请输入大于 0 的保留份数，或留空以保留全部。")
        }
        let 目标 = try 录音库备份.检查目标(URL(fileURLWithPath: 路径), 应用目录: 应用目录)
        let 时间变化 = 新配置.小时 != 当前配置.小时 || 新配置.分钟 != 当前配置.分钟
        if 新配置.自动 != 当前配置.自动 ||
            (新配置.自动 && (新配置.频次 != 当前配置.频次 || 时间变化)) {
            计划版本 = UUID()
        }
        if 新配置.自动 {
            let 重算起点 = !当前配置.自动 || 当前配置.频次 != 新配置.频次
            if 重算起点 {
                计划起算日 = Self.民用日期(现在, 日历: 日历)
            }
            if 重算起点 || 时间变化 {
                已处理计划截至 = 现在
            }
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
        guard !正在备份, !恢复锁定, 核对中断计划() else { return }
        开始备份(计划: nil, 不备份原始音频: 不备份原始音频)
    }

    package func 检查自动计划(现在: Date = .now, 日历: Calendar = 本地日历) {
        guard !正在备份, !恢复锁定, 核对中断计划(),
              当前配置.自动, !当前配置.目录.isEmpty,
              let 截至 = 已处理计划截至,
              let 最近 = Self.最近应执行计划(现在: 现在, 配置: 当前配置, 起算日: 计划起算日, 日历: 日历),
              最近.时间 > 截至,
              已处理计划日期.map({ 最近.日期 > $0 }) ?? true else { return }
        开始备份(计划: 最近, 不备份原始音频: 当前配置.不备份原始音频)
    }

    package nonisolated static var 本地日历: Calendar {
        var 日历 = Calendar(identifier: .gregorian)
        日历.timeZone = .autoupdatingCurrent
        return 日历
    }

    private static let 日期日历: Calendar = {
        var 日历 = Calendar(identifier: .gregorian)
        日历.timeZone = .gmt
        return 日历
    }()

    // 用 UTC 零点编码本地年月日。时区改变时起算日和已执行日期不漂移。
    private static func 民用日期(_ 时间: Date, 日历: Calendar) -> Date? {
        日期日历.date(from: 日历.dateComponents([.year, .month, .day], from: 时间))
    }

    private static func 最近应执行计划(
        现在: Date, 配置: 配置, 起算日: Date?, 日历: Calendar
    ) -> (日期: Date, 时间: Date)? {
        guard let 今天 = 民用日期(现在, 日历: 日历) else { return nil }
        let 间隔 = 配置.频次.rawValue
        var 候选日期 = 今天
        if 配置.频次 != .每天 {
            guard let 起算日,
                  let 天数 = 日期日历.dateComponents([.day], from: 起算日, to: 今天).day,
                  天数 >= 间隔,
                  let 周期日期 = 日期日历.date(byAdding: .day, value: -(天数 % 间隔), to: 今天)
            else { return nil }
            候选日期 = 周期日期
        }

        let 条件 = DateComponents(hour: 配置.小时, minute: 配置.分钟, second: 0)
        func 当地时间(_ 日期: Date) -> Date? {
            let 年月日 = 日期日历.dateComponents([.year, .month, .day], from: 日期)
            guard let 当天 = 日历.date(from: 年月日) else { return nil }
            let 日首 = 日历.startOfDay(for: 当天)
            return 日历.nextDate(after: 日首.addingTimeInterval(-1), matching: 条件,
                                matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }
        if let 时间 = 当地时间(候选日期), 时间 <= 现在 { return (候选日期, 时间) }
        guard let 上期 = 日期日历.date(byAdding: .day, value: -间隔, to: 候选日期),
              配置.频次 == .每天 || 起算日.map({ 上期 > $0 }) == true,
              let 时间 = 当地时间(上期), 时间 <= 现在 else { return nil }
        return (上期, 时间)
    }

    private func 开始备份(计划: (日期: Date, 时间: Date)?, 不备份原始音频: Bool) {
        guard !恢复锁定, !正在备份, !当前配置.目录.isEmpty else { return }
        let 自动 = 计划 != nil
        let 配置 = 当前配置
        let 目标 = URL(fileURLWithPath: 配置.目录, isDirectory: true)
        let 应用目录 = self.应用目录
        let 开始时间 = Date.now
        let 位置 = 录音库备份.发布位置(目标: 目标, 创建时间: 开始时间)
        let 执行 = 计划.map { 自动执行(版本: 计划版本, 日期: $0.日期, 时间: $0.时间, 位置: 位置) }
        if let 执行 {
            待核对计划 = 执行
            写入偏好()
            guard 偏好.synchronize() else {
                待核对计划 = nil
                完成计划(执行)
                当前状态 = .失败("无法保存自动备份执行记录，请重试备份。")
                return
            }
        }
        当前状态 = .进行中(自动: 自动, 进度: 0)
        Task {
            defer {
                if let 执行 { 完成计划(执行) }
                写入偏好()
            }
            do {
                // 先在主线程固定源库视图，再在后台复制和校验。
                let 已检查目标 = try 录音库备份.检查目标(目标, 应用目录: 应用目录)
                guard 已检查目标.path == 目标.path else {
                    throw 备份错误(说明: "备份文件夹路径已变化，请重新选择目录。")
                }
                let 快照 = try 库.备份快照(应用目录: 应用目录, 时间: 开始时间, 包含原始音频: !不备份原始音频)
                let 清理提示: String? = try await Task.detached(priority: .utility) { [weak self] in
                    let 新备份 = try await 快照.写入(位置: 位置) { [weak self] 进度 in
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

    private func 核对中断计划() -> Bool {
        guard let 执行 = 待核对计划 else { return true }
        do {
            let 目标 = try 录音库备份.检查目标(执行.位置.目标, 应用目录: 应用目录)
            guard 目标.path == 执行.位置.目标.path else {
                throw 备份错误(说明: "上次备份文件夹路径已变化。")
            }
            if try 执行.位置.核对是否发布() {
                上次成功 = max(上次成功 ?? .distantPast, 执行.位置.创建时间)
                完成计划(执行)
            } else {
                待核对计划 = nil
            }
            if case .失败 = 当前状态 { 当前状态 = .空闲 }
            写入偏好()
            return true
        } catch {
            当前状态 = .失败("无法核对上次自动备份：\(error.localizedDescription)")
            return false
        }
    }

    private func 完成计划(_ 执行: 自动执行) {
        待核对计划 = nil
        guard 执行.版本 == 计划版本 else { return }
        已处理计划截至 = 执行.时间
        已处理计划日期 = 执行.日期
    }

    private func 更新进度(自动: Bool, 进度: Double) {
        当前状态 = .进行中(自动: 自动, 进度: 进度)
    }

    private func 写入偏好() {
        var 值: [String: Any] = [
            "目录": 当前配置.目录, "自动": 当前配置.自动, "小时": 当前配置.小时, "分钟": 当前配置.分钟,
            "频次": 当前配置.频次.rawValue,
            "保留份数": 当前配置.保留份数 ?? 0, "不备份原始音频": 当前配置.不备份原始音频
        ]
        值["已处理计划截至"] = 已处理计划截至
        值["计划起算日"] = 计划起算日
        值["已处理计划日期"] = 已处理计划日期
        值["上次成功"] = 上次成功
        值["计划版本"] = 计划版本.uuidString
        if let 待核对计划 {
            do { 值["待核对计划"] = try PropertyListEncoder().encode(待核对计划) }
            catch { preconditionFailure("无法编码自动备份记录：\(error.localizedDescription)") }
        }
        偏好.set(值, forKey: 偏好键)
    }
}
