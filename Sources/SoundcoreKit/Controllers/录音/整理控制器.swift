import CryptoKit
import Foundation
import Observation

@MainActor @Observable
public final class 整理控制器 {
    public enum 类型: String, CaseIterable, Sendable {
        case 摘要, 待办

        public var 显示名称: String { self == .待办 ? "关键事项" : rawValue }
    }

    package enum 标签类型: String, CaseIterable, Sendable {
        case 摘要
        case 待办 = "关键事项"
        case 文字稿

        fileprivate var 字段: WritableKeyPath<结果, [String]?> {
            switch self {
            case .摘要: \.摘要标签
            case .待办: \.待办标签
            case .文字稿: \.文字稿标签
            }
        }
    }

    package struct 标签键: Hashable {
        package let 编号: UInt32
        package let 类型: 标签类型

        package init(_ 编号: UInt32, _ 类型: 标签类型) {
            self.编号 = 编号
            self.类型 = 类型
        }

        package init(_ 整理键: 键) {
            self.init(整理键.编号, 整理键.类型 == .摘要 ? .摘要 : .待办)
        }
    }

    public enum 事项类别: String, Codable, CaseIterable, Sendable {
        case 行动, 决定与约束, 未决问题
    }

    public struct 待办: Codable, Identifiable, Equatable {
        public var id = UUID()
        public var 正文: String
        public var 完成 = false
        var 类别: 事项类别?
        fileprivate var 生成正文: String?

        public var 显示类别: 事项类别 { 类别 ?? .行动 }
    }

    public struct 结果: Codable, Equatable {
        public var 摘要: String?
        public var 待办列表: [待办]?
        fileprivate var 摘要标签: [String]?
        fileprivate var 待办标签: [String]?
        fileprivate var 文字稿标签: [String]?
        fileprivate var 创建过的标签: [String]?
        fileprivate var 摘要来源: String?
        fileprivate var 待办来源: String?
    }

    public struct 草稿 {
        fileprivate let 来源: String
        public let 内容: 结果
    }

    public struct 键: Hashable {
        public let 编号: UInt32
        public let 类型: 类型

        public init(_ 编号: UInt32, _ 类型: 类型) {
            self.编号 = 编号
            self.类型 = 类型
        }
    }

    public enum 标题建议: Equatable {
        case 生成中, 候选(String), 失败(String)
    }

    public private(set) var 结果列表: [UInt32: 结果] = [:] {
        didSet { 搜索版本 &+= 1 }
    }
    package private(set) var 搜索版本 = 0
    public private(set) var 草稿列表: [键: 草稿] = [:]
    public private(set) var 处理中: Set<键> = []
    public private(set) var 错误: [键: String] = [:]
    public private(set) var 标题建议列表: [UInt32: 标题建议] = [:]
    @ObservationIgnored private var 标题任务: [UInt32: Task<Void, Never>] = [:]
    private let 目录: URL
    var 恢复锁定 = false
    var 正在写内容: Bool { !处理中.isEmpty || !标题任务.isEmpty }

    func 载入恢复库(_ 新库: 整理控制器) {
        结果列表 = 新库.结果列表
        草稿列表 = [:]
        错误 = [:]
        标题建议列表 = [:]
    }
    private let 请求: (String, 类型) async throws -> 整理服务.产出
    private let 请求标题: (String) async throws -> String

    public convenience init(目录: URL) throws {
        try self.init(目录: 目录, 请求: 整理服务.生成)
    }

    init(目录: URL, 请求标题: @escaping (String) async throws -> String = 整理服务.推荐标题,
         请求: @escaping (String, 类型) async throws -> 整理服务.产出) throws {
        self.目录 = 目录
        self.请求 = 请求
        self.请求标题 = 请求标题
        try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
        try 完成待写标签删除()
        for 文件 in try FileManager.default.contentsOfDirectory(at: 目录, includingPropertiesForKeys: nil)
        where 文件.pathExtension == "json" {
            guard let 编号 = UInt32(文件.deletingPathExtension().lastPathComponent) else { continue }
            结果列表[编号] = try JSONDecoder().decode(结果.self, from: Data(contentsOf: 文件))
        }
    }

    public func 已有(_ 键: 键) -> Bool {
        let 结果 = 结果列表[键.编号]
        return 键.类型 == .摘要 ? 结果?.摘要 != nil : 结果?.待办列表 != nil
    }

    public func 已过期(_ 键: 键, _ 稿: 转录控制器.文字稿?) -> Bool {
        guard let 稿, 稿.有文字, 已有(键), let 结果 = 结果列表[键.编号] else { return false }
        return (键.类型 == .摘要 ? 结果.摘要来源 : 结果.待办来源) != 来源(稿)
    }

    public func 待整理(_ 编号: UInt32, _ 稿: 转录控制器.文字稿?) -> [类型] {
        guard 稿?.有文字 == true else { return [] }
        return 类型.allCases.filter {
            let 键 = 键(编号, $0)
            return !已有(键) || 已过期(键, 稿)
        }
    }

    public func 生成(_ 键: 键, 转录: 转录控制器) async {
        guard !恢复锁定, let 稿 = 转录.文字稿列表[键.编号], 稿.有文字, 处理中.insert(键).inserted else { return }
        let 版本 = 来源(稿)
        let 请求时事项 = 键.类型 == .待办 ? 结果列表[键.编号]?.待办列表 ?? [] : []
        错误[键] = nil
        defer { 处理中.remove(键) }

        do {
            let 正文 = 稿.段落列表.compactMap(\.文字).joined(separator: "\n")
            let 回复 = try await 请求(正文, 键.类型)
            guard let 当前稿 = 转录.文字稿列表[键.编号], 来源(当前稿) == 版本 else {
                throw 整理错误("文字稿已变化，请重新生成")
            }
            var 更新 = 结果列表[键.编号] ?? 结果()
            switch 键.类型 {
            case .摘要:
                更新.摘要 = 回复.摘要
                更新.摘要来源 = 版本
            case .待办:
                let 当前事项 = 更新.待办列表 ?? []
                let 当前编号 = Set(当前事项.map(\.id))
                let 请求中已删除 = Set(请求时事项.filter { !当前编号.contains($0.id) }.map { $0.生成正文 ?? $0.正文 })
                var 原有 = 当前事项.reduce(into: [String: 待办]()) { 原有, 条 in
                    let 文字 = 条.生成正文 ?? 条.正文
                    if 原有[文字] == nil { 原有[文字] = 条 }
                }
                更新.待办列表 = 回复.待办列表.filter { !请求中已删除.contains($0.text) }.map { 事项 in
                    var 条 = 原有.removeValue(forKey: 事项.text) ?? 待办(正文: 事项.text)
                    条.类别 = 事项.category
                    return 条
                }
                更新.待办来源 = 版本
            }
            if !已有(键) {
                try 保存(更新, 编号: 键.编号)
            }
            else { 草稿列表[键] = 草稿(来源: 版本, 内容: 更新) }
        } catch {
            错误[键] = error.localizedDescription
        }
    }

    public func 保存摘要(_ 正文: String, 编号: UInt32, 稿: 转录控制器.文字稿?) throws {
        let 正文 = 正文.trimmingCharacters(in: .whitespacesAndNewlines)
        var 当前 = 结果列表[编号] ?? 结果()
        guard (当前.摘要 ?? "") != 正文 else { return }
        当前.摘要 = 正文
        当前.摘要来源 = 稿.flatMap { $0.有文字 ? 来源($0) : nil }
        try 保存(当前, 编号: 编号)
    }

    public func 生成标题(编号: UInt32, 稿: 转录控制器.文字稿?) {
        guard !恢复锁定, let 稿, 稿.有文字, 标题任务[编号] == nil else { return }
        标题建议列表[编号] = .生成中
        标题任务[编号] = Task {
            defer { if !Task.isCancelled { 标题任务[编号] = nil } }
            do {
                try Task.checkCancellation()
                let 正文 = 稿.段落列表.compactMap(\.文字).joined(separator: "\n")
                let 候选 = try await 请求标题(正文)
                try Task.checkCancellation()
                标题建议列表[编号] = .候选(候选)
            } catch {
                if !Task.isCancelled { 标题建议列表[编号] = .失败(error.localizedDescription) }
            }
        }
    }

    public func 取消标题建议(编号: UInt32) {
        标题任务.removeValue(forKey: 编号)?.cancel()
        标题建议列表[编号] = nil
    }

    public func 确认(_ 键: 键, 稿: 转录控制器.文字稿?, 选中: Set<UUID>? = nil) {
        guard let 草稿 = 草稿列表[键], let 稿, 草稿.来源 == 来源(稿) else {
            草稿列表[键] = nil
            错误[键] = "文字稿已变化，请重新生成"
            return
        }
        var 当前 = 结果列表[键.编号] ?? 结果()
        switch 键.类型 {
        case .摘要:
            当前.摘要 = 草稿.内容.摘要
            当前.摘要来源 = 草稿.来源
        case .待办:
            let 旧 = 当前.待办列表 ?? []
            let 新 = 草稿.内容.待办列表 ?? []
            let 旧编号 = Set(旧.map(\.id))
            let 新按编号 = Dictionary(uniqueKeysWithValues: 新.map { ($0.id, $0) })
            当前.待办列表 = 旧.compactMap { 条 in
                guard 选中?.contains(条.id) ?? true else { return 条 }
                guard let 新条 = 新按编号[条.id] else { return nil }
                var 更新 = 条
                更新.类别 = 新条.类别
                return 更新
            } + 新.filter { !旧编号.contains($0.id) && (选中?.contains($0.id) ?? true) }
            当前.待办来源 = 草稿.来源
        }
        do {
            try 保存(当前, 编号: 键.编号)
            草稿列表[键] = nil
            错误[键] = nil
        } catch { 错误[键] = error.localizedDescription }
    }

    public func 保留(_ 键: 键, 稿: 转录控制器.文字稿? = nil) {
        if 键.类型 == .摘要, let 稿, let 草稿 = 草稿列表[键],
           草稿.来源 == 来源(稿), var 当前 = 结果列表[键.编号], 当前.摘要 != nil {
            当前.摘要来源 = 草稿.来源
            do { try 保存(当前, 编号: 键.编号) }
            catch { 错误[键] = error.localizedDescription; return }
        }
        草稿列表[键] = nil
        错误[键] = nil
    }

    public func 切换待办(_ 编号: UInt32, _ id: UUID) {
        let 键 = 键(编号, .待办)
        guard var 结果 = 结果列表[编号],
              let 索引 = 结果.待办列表?.firstIndex(where: { $0.id == id }) else { return }
        结果.待办列表?[索引].完成.toggle()
        do {
            try 保存(结果, 编号: 编号)
            错误[键] = nil
        } catch { 错误[键] = error.localizedDescription }
    }

    public func 编辑待办(_ 编号: UInt32, _ id: UUID, 正文: String) throws {
        let 正文 = 正文.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !正文.isEmpty else { return }
        guard var 结果 = 结果列表[编号], var 事项 = 结果.待办列表,
              let 索引 = 事项.firstIndex(where: { $0.id == id }) else {
            throw 整理错误("关键事项已不存在")
        }
        guard 事项[索引].正文 != 正文 else { return }
        事项[索引].生成正文 = 事项[索引].生成正文 ?? 事项[索引].正文
        事项[索引].正文 = 正文
        结果.待办列表 = 事项
        try 保存(结果, 编号: 编号)

        let 键 = 键(编号, .待办)
        if let 草稿 = 草稿列表[键],
           let 候选索引 = 草稿.内容.待办列表?.firstIndex(where: { $0.id == id }) {
            var 内容 = 草稿.内容
            内容.待办列表?[候选索引].正文 = 正文
            草稿列表[键] = .init(来源: 草稿.来源, 内容: 内容)
        }
    }

    public func 删除待办(_ 编号: UInt32, _ id: UUID) throws {
        guard var 结果 = 结果列表[编号],
              let 索引 = 结果.待办列表?.firstIndex(where: { $0.id == id }) else { return }
        结果.待办列表?.remove(at: 索引)
        try 保存(结果, 编号: 编号)

        let 键 = 键(编号, .待办)
        if let 草稿 = 草稿列表[键] {
            var 内容 = 草稿.内容
            内容.待办列表?.removeAll { $0.id == id }
            草稿列表[键] = .init(来源: 草稿.来源, 内容: 内容)
        }
    }

    public var 标签目录: [String] {
        var 已见: Set<String> = []
        return 结果列表.values.flatMap { $0.创建过的标签 ?? [] }
            .filter { 已见.insert(标签标识($0)).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func 标签关联计数(录音编号: Set<UInt32>) -> [String: Int] {
        标签关联计数(录音编号: 录音编号, 文字稿: [:])
    }

    package func 标签关联计数(录音编号: Set<UInt32>, 文字稿: [UInt32: 转录控制器.文字稿]) -> [String: Int] {
        var 计数: [String: Int] = [:]
        for (编号, 结果) in 结果列表 where 录音编号.contains(编号) {
            for 类型 in 标签类型.allCases {
                guard let 标签组 = 结果[keyPath: 类型.字段], !标签组.isEmpty,
                      可编辑标签(.init(编号, 类型), 稿: 文字稿[编号]) else { continue }
                for 标识 in Set(标签组.map(标签标识)) {
                    计数[标识, default: 0] += 1
                }
            }
        }
        return 计数
    }

    public func 含标签的内容数(_ 名称: Set<String>) -> Int {
        let 标识 = Set(名称.map(标签标识))
        return 结果列表.values.reduce(0) { 数量, 结果 in
            标签类型.allCases.reduce(数量) { 数量, 类型 in
                let 标签 = 结果[keyPath: 类型.字段]
                return (标签 ?? []).contains { 标识.contains(标签标识($0)) } ? 数量 + 1 : 数量
            }
        }
    }

    public func 删除标签(_ 名称: Set<String>) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        try 完成待写标签删除()
        let 标识 = Set(名称.map(标签标识))
        func 保留(_ 标签: [String]?) -> [String]? {
            标签?.filter { !标识.contains(标签标识($0)) }
        }
        var 变更: [UInt32: 结果] = [:]
        for (编号, 原结果) in 结果列表 {
            var 更新 = 原结果
            for 类型 in 标签类型.allCases {
                更新[keyPath: 类型.字段] = 保留(更新[keyPath: 类型.字段])
            }
            更新.创建过的标签 = 保留(更新.创建过的标签)
            if 更新 != 原结果 { 变更[编号] = 更新 }
        }
        guard !变更.isEmpty else { return }
        // 先原子写入整批变更，重启或下次写入时可重放未完成的落盘。
        try JSONEncoder().encode(变更).write(to: 标签删除记录, options: .atomic)
        结果列表.merge(变更) { _, 新值 in 新值 }
        try 完成待写标签删除()
    }

    private var 标签删除记录: URL { 目录.appendingPathComponent("pending-tag-deletion.json") }

    private func 完成待写标签删除() throws {
        let 数据: Data
        do { 数据 = try Data(contentsOf: 标签删除记录) }
        catch let 错误 as CocoaError where 错误.code == .fileReadNoSuchFile { return }
        let 变更 = try JSONDecoder().decode([UInt32: 结果].self, from: 数据)
        for (编号, 结果) in 变更 { try 写入(结果, 编号: 编号) }
        try FileManager.default.removeItem(at: 标签删除记录)
    }

    public func 标签(_ 键: 键) -> [String] {
        内容标签(.init(键))
    }

    package func 内容标签(_ 键: 标签键) -> [String] {
        结果列表[键.编号]?[keyPath: 键.类型.字段] ?? []
    }

    package func 有效内容标签(_ 键: 标签键, 稿: 转录控制器.文字稿?) -> [String] {
        let 标签 = 内容标签(键)
        return !标签.isEmpty && 可编辑标签(键, 稿: 稿) ? 标签 : []
    }

    package func 可编辑标签(_ 键: 标签键, 稿: 转录控制器.文字稿?) -> Bool {
        let 结果 = 结果列表[键.编号]
        switch 键.类型 {
        case .摘要: return 结果?.摘要 != nil
        case .待办: return 结果?.待办列表 != nil
        case .文字稿: return 稿?.有文字 == true && 稿?.已完成 == true
        }
    }

    public func 标签标识(_ 名称: String) -> String {
        名称.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCompatibilityMapping.lowercased()
    }

    public func 切换标签(_ 名称: String, 于 键: 键) throws {
        try 切换内容标签(名称, 于: .init(键), 稿: nil)
    }

    package func 切换内容标签(_ 名称: String, 于 键: 标签键, 稿: 转录控制器.文字稿?) throws {
        let 名称 = 名称.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !名称.isEmpty, 名称.count <= 5 else { throw 整理错误("标签名称须为 1 至 5 个字") }
        guard 可编辑标签(键, 稿: 稿) else { throw 整理错误("请先生成" + 键.类型.rawValue) }
        var 结果 = 结果列表[键.编号] ?? 结果()
        let 标识 = 标签标识(名称)
        var 当前 = 内容标签(键)
        if let 位置 = 当前.firstIndex(where: { 标签标识($0) == 标识 }) {
            当前.remove(at: 位置)
        } else if let 已有 = 标签目录.first(where: { 标签标识($0) == 标识 }) {
            当前.append(已有)
        } else {
            当前.append(名称)
            结果.创建过的标签 = (结果.创建过的标签 ?? []) + [名称]
        }
        结果[keyPath: 键.类型.字段] = 当前
        try 保存(结果, 编号: 键.编号)
    }

    public func 推荐标签(_ 键: 键) async throws -> [String] {
        try await 推荐内容标签(.init(键), 稿: nil)
    }

    package func 推荐内容标签(_ 键: 标签键, 稿: 转录控制器.文字稿?) async throws -> [String] {
        guard 可编辑标签(键, 稿: 稿) else { return [] }
        let 结果 = 结果列表[键.编号]
        let 正文: String
        switch 键.类型 {
        case .摘要: 正文 = 结果?.摘要 ?? ""
        case .待办: 正文 = (结果?.待办列表 ?? []).map(\.正文).joined(separator: "\n")
        case .文字稿: 正文 = 稿?.段落列表.compactMap(\.文字).joined(separator: "\n") ?? ""
        }
        guard !正文.isEmpty else { return [] }
        let 目录 = 标签目录
        let 建议 = try await 整理服务.推荐标签(正文, 已有: 目录)
        let 最新目录 = 标签目录
        var 已见 = Set(内容标签(键).map(标签标识))
        let 候选 = 建议.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 5 && 已见.insert(标签标识($0)).inserted }
            .map { 名称 in 最新目录.first { 标签标识($0) == 标签标识(名称) } ?? 名称 }
        return Array((候选.filter { 最新目录.contains($0) } + 候选.filter { !最新目录.contains($0) }).prefix(3))
    }

    func 正在处理(_ 编号: UInt32) -> Bool { 处理中.contains { $0.编号 == 编号 } }

    func 清除内容(_ 编号: UInt32) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        try 完成待写标签删除()
        try 清除录音文件(目录.appendingPathComponent("\(编号).json"))
        取消标题建议(编号: 编号)
        标题建议列表[编号] = nil
        结果列表[编号] = nil
        for 类型 in 类型.allCases {
            草稿列表[键(编号, 类型)] = nil
            错误[键(编号, 类型)] = nil
        }
    }

    private func 保存(_ 结果: 结果, 编号: UInt32) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        try 完成待写标签删除()
        try 写入(结果, 编号: 编号)
        结果列表[编号] = 结果
    }

    private func 写入(_ 结果: 结果, 编号: UInt32) throws {
        try JSONEncoder().encode(结果).write(to: 目录.appendingPathComponent("\(编号).json"), options: .atomic)
    }

    private func 来源(_ 稿: 转录控制器.文字稿) -> String {
        let 正文 = 稿.段落列表.compactMap(\.文字).joined(separator: "\n")
        return SHA256.hash(data: Data(正文.utf8)).description
    }
}
