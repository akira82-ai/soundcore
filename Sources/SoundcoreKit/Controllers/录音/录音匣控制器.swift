import Foundation

@MainActor
public final class 录音匣控制器 {
    private let 录音库: 本机录音库

    public init(录音库: 本机录音库) {
        self.录音库 = 录音库
    }

    public var 所有录音: [本机录音库.条目] { 录音库.列表 }

    public var 回收站: [本机录音库.条目] { 录音库.回收站 }

    package func 导入音频(_ 文件: URL) async throws -> UInt32 {
        try await 录音库.导入音频(文件, 录制时间: .now)
    }

    public func 移入回收站(_ 编号: Set<UInt32>) throws { try 录音库.移入回收站(编号) }
    public func 恢复(_ 编号: Set<UInt32>) throws { try 录音库.恢复(编号) }

    public func 彻底删除(_ 编号: Set<UInt32>, 转录: 转录控制器, 整理: 整理控制器) throws {
        guard !编号.contains(where: { 转录.正在处理($0) || 整理.正在处理($0) }) else {
            throw 录音库错误("所选录音正在处理，请稍后重试")
        }
        try 录音库.彻底删除(编号) {
            try 转录.清除内容($0)
            try 整理.清除内容($0)
        }
    }

    package func 最近回听(_ 列表: [本机录音库.条目])
        -> (录音: 本机录音库.条目, 进度: 本机录音库.回听进度)? {
        let 候选 = 列表.compactMap { 录音 -> (录音: 本机录音库.条目, 进度: 本机录音库.回听进度)? in
            guard 录音.删除 == nil, let 进度 = 录音.回听进度, 进度.可续播 else { return nil }
            return (录音, 进度)
        }
        return 候选.sorted {
            if $0.进度.播放时间 != $1.进度.播放时间 { return $0.进度.播放时间 > $1.进度.播放时间 }
            return $0.录音.编号 > $1.录音.编号
        }.first {
            $0.进度.音频 == 本机录音库.回听进度.音频标识(文件: 回听文件(编号: $0.录音.编号))
        }
    }

    package func 保存回听进度(_ 进度: 本机录音库.回听进度, 编号: UInt32) throws {
        try 录音库.保存回听进度(进度, 编号: 编号)
    }

    package func 清除回听进度(_ 预期: 本机录音库.回听进度, 编号: UInt32) throws {
        try 录音库.清除回听进度(预期, 编号: 编号)
    }

    public var 总数: Int { 录音库.列表.count }

    public static let 录音列表时区 = TimeZone(identifier: "Asia/Shanghai")!

    public enum 日期组: String, CaseIterable {
        case 今天, 昨天, 本周, 本月, 更早, 日期未知
    }

    public func 分组(
        搜索: String, 仅加星: Bool, 已删除: Bool = false, 现在: Date = .now, 时区: TimeZone = 录音匣控制器.录音列表时区,
        包含: (本机录音库.条目) -> Bool = { _ in true },
        补充匹配: (本机录音库.条目) -> Bool = { _ in false }
    ) -> [(日期: 日期组, 录音: [本机录音库.条目])] {
        let 条目 = 匹配录音(搜索: 搜索, 仅加星: 仅加星, 已删除: 已删除, 包含: 包含, 补充匹配: 补充匹配)
        var 日历 = Calendar(identifier: .gregorian)
        日历.timeZone = 时区
        日历.firstWeekday = 2
        let 今天 = 日历.dateInterval(of: .day, for: 现在)
        let 昨天 = 今天.flatMap { 日历.dateInterval(of: .day, for: $0.start.addingTimeInterval(-1)) }
        let 本周 = 日历.dateInterval(of: .weekOfYear, for: 现在)
        let 本月 = 日历.dateInterval(of: .month, for: 现在)
        let 分组 = Dictionary(grouping: 条目) { 条目 -> 日期组 in
            guard let 日期 = 条目.录制时间 else { return .日期未知 }
            if let 今天, 日期 >= 今天.start, 日期 < 今天.end { return .今天 }
            if let 昨天, 日期 >= 昨天.start, 日期 < 昨天.end { return .昨天 }
            if let 本周, let 今天, 日期 >= 本周.start, 日期 < 今天.start { return .本周 }
            if let 本月, 日期 >= 本月.start, 日期 < 本月.end { return .本月 }
            return .更早
        }
        return 日期组.allCases.compactMap { 日期 in
            分组[日期].map { 条目 in
                (日期, 条目.sorted(by: Self.录制顺序))
            }
        }
    }

    public func 按时长排序(
        搜索: String, 仅加星: Bool, 已删除: Bool = false,
        包含: (本机录音库.条目) -> Bool = { _ in true },
        补充匹配: (本机录音库.条目) -> Bool = { _ in false }
    ) -> [本机录音库.条目] {
        匹配录音(搜索: 搜索, 仅加星: 仅加星, 已删除: 已删除, 包含: 包含, 补充匹配: 补充匹配)
            .sorted { $0.时长 > $1.时长 }
    }

    package func 下一条待处理(当前: UInt32, 按时长: Bool, 待处理编号: Set<UInt32>) -> 本机录音库.条目? {
        guard !待处理编号.isEmpty else { return nil }
        // 当前录音整理完成后仍参与定位，才能从原来的位置继续。
        let 顺序 = 按时长 ? 按时长排序(搜索: "", 仅加星: false)
            : 分组(搜索: "", 仅加星: false).flatMap(\.录音)
        guard let 当前索引 = 顺序.firstIndex(where: { $0.id == 当前 }) else { return nil }
        return 顺序.suffix(from: 当前索引 + 1).first { 待处理编号.contains($0.id) }
            ?? 顺序.prefix(当前索引).first { 待处理编号.contains($0.id) }
    }

    private func 匹配录音(
        搜索: String, 仅加星: Bool, 已删除: Bool, 包含: (本机录音库.条目) -> Bool,
        补充匹配: (本机录音库.条目) -> Bool
    ) -> [本机录音库.条目] {
        let 关键词 = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
        return (已删除 ? 录音库.回收站 : 录音库.列表).filter {
            包含($0) && (!仅加星 || $0.已加星 == true) &&
                (关键词.isEmpty || $0.标题.localizedStandardContains(关键词) || 补充匹配($0))
        }
    }

    nonisolated private static func 录制分钟(_ 条目: 本机录音库.条目) -> Double {
        条目.录制时间.map { floor($0.timeIntervalSinceReferenceDate / 60) } ?? -.infinity
    }

    nonisolated private static func 录制顺序(_ 左: 本机录音库.条目, _ 右: 本机录音库.条目) -> Bool {
        let 左分钟 = 录制分钟(左)
        let 右分钟 = 录制分钟(右)
        if 左分钟 != 右分钟 { return 左分钟 > 右分钟 }
        let 左导入 = 左.本地导入 == true
        let 右导入 = 右.本地导入 == true
        if 左导入 != 右导入 { return 左导入 }
        guard 左导入 else { return false }
        if 左.录制时间 != 右.录制时间 {
            return (左.录制时间 ?? .distantPast) > (右.录制时间 ?? .distantPast)
        }
        return 左.编号 < 右.编号
    }

    public nonisolated static func 搜索文字稿(
        _ 文字稿: [UInt32: 转录控制器.文字稿], 关键词: String
    ) -> [UInt32: 转录控制器.段落] {
        guard !关键词.isEmpty else { return [:] }
        var 结果: [UInt32: 转录控制器.段落] = [:]
        for (编号, 稿) in 文字稿 {
            guard !Task.isCancelled else { break }
            结果[编号] = 稿.段落列表.first { $0.文字?.localizedStandardContains(关键词) == true }
        }
        return 结果
    }

    public func 回听文件(编号: UInt32) -> URL {
        录音库.回听文件(编号: 编号)
    }

    public func 切换加星(_ 条目: 本机录音库.条目) throws {
        try 录音库.设置加星(条目.已加星 != true, 编号: 条目.编号)
    }

    public func 保存标题(_ 标题: String, 编号: UInt32) throws {
        try 录音库.设置标题(标题, 编号: 编号)
    }
}
