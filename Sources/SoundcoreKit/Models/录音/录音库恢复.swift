import Foundation

package struct 可恢复备份: Identifiable, Equatable, Sendable {
    package var id: URL { 目录 }
    let 目录: URL
    package let 时间: Date
    package let 大小: Int64?
    package let 含音频: Bool
    package let 错误: String?
}

package struct 恢复校验错误: LocalizedError {
    let 说明: String
    package var errorDescription: String? { 说明 }
}

struct 录音库恢复: Sendable {
    private static let 库目录 = ["录音", "文字稿", "整理"]
    private static let 索引路径 = "录音/录音索引.json"
    let 应用目录: URL
    var 事务: URL { 应用目录.appendingPathComponent(".录音库恢复") }
    var 新库: URL { 事务.appendingPathComponent("新库") }
    var 旧库: URL { 事务.appendingPathComponent("旧库") }
    private var 已提交: URL { 事务.appendingPathComponent("已提交") }

    static func 列出(_ 目录: URL) throws -> [可恢复备份] {
        let 内容 = try FileManager.default.contentsOfDirectory(at: 目录, includingPropertiesForKeys: nil,
                                                            options: .skipsHiddenFiles)
        return 内容.compactMap { 地址 -> 可恢复备份? in
            let 名称 = 地址.lastPathComponent
            guard 名称.hasPrefix("声笺备份-"), UUID(uuidString: String(名称.suffix(36))) != nil else { return nil }
            do {
                let (清单, 大小) = try 检查(地址)
                return .init(目录: 地址, 时间: 清单.创建时间, 大小: 大小, 含音频: 清单.包含原始音频 ?? true, 错误: nil)
            } catch {
                let 时间 = (try? 地址.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return .init(目录: 地址, 时间: 时间, 大小: nil, 含音频: false, 错误: error.localizedDescription)
            }
        }.sorted { 左, 右 in
            左.时间 == 右.时间 ? 左.id.lastPathComponent > 右.id.lastPathComponent : 左.时间 > 右.时间
        }
    }

    private static func 检查(_ 目录: URL) throws -> (录音库备份.清单, Int64) {
        try 检查类型(目录, 是目录: true)
        let 清单地址 = 目录.appendingPathComponent("manifest.json")
        try 检查类型(清单地址, 是目录: false)
        let 解码器 = JSONDecoder()
        解码器.dateDecodingStrategy = .iso8601
        let 清单 = try 解码器.decode(录音库备份.清单.self, from: Data(contentsOf: 清单地址))
        guard 清单.格式版本 == 1 || (清单.格式版本 == 2 && 清单.包含原始音频 != nil) else {
            throw 备份错误(说明: "这份备份的格式版本不受支持。")
        }
        let 路径 = Set(清单.文件列表.map(\.路径))
        guard 路径.count == 清单.文件列表.count, 路径.contains(索引路径) else {
            throw 备份错误(说明: "备份清单缺少录音索引或包含重复文件。")
        }
        var 总大小: Int64 = 0
        for 文件 in 清单.文件列表 {
            let 分段 = 文件.路径.split(separator: "/", omittingEmptySubsequences: false)
            guard 分段.count == 2, 合法文件(文件.路径, 目录: String(分段[0]), 文件名: String(分段[1])),
                  文件.字节数 >= 0, 文件.sha256.utf8.count == 64,
                  文件.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw 备份错误(说明: "备份清单包含无效的文件记录。")
            }
            let (合计, 溢出) = 总大小.addingReportingOverflow(文件.字节数)
            guard !溢出 else { throw 备份错误(说明: "备份大小超出支持范围。") }
            总大小 = 合计
        }
        for 名称 in Set(清单.文件列表.map { String($0.路径.prefix { $0 != "/" }) }) {
            try 检查类型(目录.appendingPathComponent(名称), 是目录: true)
        }
        for 文件 in 清单.文件列表 {
            let 地址 = 目录.appendingPathComponent(文件.路径)
            try 检查类型(地址, 是目录: false)
            guard let 大小 = try 地址.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(大小) == 文件.字节数 else {
                throw 备份错误(说明: "备份文件大小不符：\(文件.路径)")
            }
        }
        return (清单, 总大小)
    }

    private static func 合法文件(_ 路径: String, 目录: String, 文件名: String) -> Bool {
        if 路径 == 索引路径 { return true }
        let 片段 = 文件名.split(separator: ".", omittingEmptySubsequences: false)
        guard 片段.count == 2, let 编号 = UInt32(片段[0]), String(编号) == 片段[0] else { return false }
        switch 目录 {
        case "录音": return ["wav", "ogg"].contains(片段[1])
        case "文字稿", "整理": return 片段[1] == "json"
        default: return false
        }
    }

    private static func 检查类型(_ 地址: URL, 是目录: Bool) throws {
        let 属性 = try 地址.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard 属性.isSymbolicLink == false, (是目录 ? 属性.isDirectory : 属性.isRegularFile) == true else {
            throw 备份错误(说明: "备份包含无效的目录或文件。")
        }
    }

    func 暂存(_ 备份: 可恢复备份, 进度: @Sendable (Double) async -> Void) async throws {
        let 清单: 录音库备份.清单
        let 大小: Int64
        do { (清单, 大小) = try Self.检查(备份.目录) }
        catch { throw 恢复校验错误(说明: error.localizedDescription) }
        guard 清单.创建时间 == 备份.时间, 大小 == 备份.大小, (清单.包含原始音频 ?? true) == 备份.含音频 else {
            throw 恢复校验错误(说明: "所选备份已变化，请关闭弹窗后重新选择。")
        }
        let 文件管理 = FileManager.default
        try 文件管理.createDirectory(at: 事务, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        for 层 in [新库, 旧库] {
            try 文件管理.createDirectory(at: 层, withIntermediateDirectories: false)
        }
        for 名称 in Self.库目录 {
            try 文件管理.createDirectory(at: 新库.appendingPathComponent(名称), withIntermediateDirectories: false)
        }
        var 已复制: Int64 = 0
        var 上次百分比 = 0
        for 文件 in 清单.文件列表 {
            let 源 = 备份.目录.appendingPathComponent(文件.路径)
            let 副本 = 新库.appendingPathComponent(文件.路径)
            guard 文件管理.createFile(atPath: 副本.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw 备份错误(说明: "无法创建恢复文件：\(文件.路径)")
            }
            let 写入 = try FileHandle(forWritingTo: 副本)
            defer { try? 写入.close() }
            var 文件字节: Int64 = 0
            let 校验 = try await 录音库备份.读取(源, 写入: 写入) { 字节 in
                文件字节 += Int64(字节)
                已复制 += Int64(字节)
                let 百分比 = Int(min(99, Double(已复制) / Double(max(1, 大小)) * 100))
                if 百分比 > 上次百分比 {
                    上次百分比 = 百分比
                    await 进度(Double(百分比) / 100)
                }
            }
            guard 文件字节 == 文件.字节数, 校验.map({ String(format: "%02x", $0) }).joined() == 文件.sha256 else {
                throw 恢复校验错误(说明: "备份文件校验失败：\(文件.路径)")
            }
            try 写入.synchronize()
        }
        try 本机录音库.校验恢复索引(目录: 新库, 路径: Set(清单.文件列表.map(\.路径)), 含音频: 备份.含音频)
    }

    // 三个目录分别换入。旧目录留在事务内，提交标记落盘前可以整体撤回。
    func 切换() throws {
        let 文件管理 = FileManager.default
        for 名称 in Self.库目录 {
            let 当前 = 应用目录.appendingPathComponent(名称)
            try Self.检查类型(当前, 是目录: true)
            try 文件管理.moveItem(at: 当前, to: 旧库.appendingPathComponent(名称))
            try 文件管理.moveItem(at: 新库.appendingPathComponent(名称), to: 当前)
        }
        try Data().write(to: 已提交, options: .atomic)
    }

    func 收尾() throws {
        let 文件管理 = FileManager.default
        guard 文件管理.fileExists(atPath: 事务.path) else { return }
        try Self.检查类型(事务, 是目录: true)
        if !文件管理.fileExists(atPath: 已提交.path) {
            for 名称 in Self.库目录 {
                let 原件 = 旧库.appendingPathComponent(名称)
                guard 文件管理.fileExists(atPath: 原件.path) else { continue }
                let 当前 = 应用目录.appendingPathComponent(名称)
                let 副本 = 新库.appendingPathComponent(名称)
                if 文件管理.fileExists(atPath: 当前.path) {
                    try 文件管理.moveItem(at: 当前, to: 副本)
                }
                try 文件管理.moveItem(at: 原件, to: 当前)
            }
        }
        // 先退出事务路径，再清理。清理中退出不会把已提交的库当成待回滚。
        let 待清理 = 应用目录.appendingPathComponent(".录音库恢复-待清理-\(UUID().uuidString)")
        try 文件管理.moveItem(at: 事务, to: 待清理)
        do { try 文件管理.removeItem(at: 待清理) }
        catch { NSLog("未能清理录音库恢复的暂存目录：%@", error.localizedDescription) }
    }
}
