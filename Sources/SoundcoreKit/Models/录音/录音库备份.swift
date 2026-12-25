import CryptoKit
import Foundation

struct 备份错误: LocalizedError {
    let 说明: String
    var errorDescription: String? { 说明 }
}

struct 录音库备份: Sendable {
    struct 文件: Codable, Equatable {
        let 路径: String
        let 字节数: Int64
        let sha256: String
    }

    struct 清单: Codable {
        let 格式版本: Int
        let 创建时间: Date
        let 文件列表: [文件]
        let 包含原始音频: Bool?
    }

    let 快照: URL
    let 创建时间: Date
    let 包含原始音频: Bool

    static func 检查目标(_ 目标: URL, 应用目录: URL) throws -> URL {
        let 目录 = 目标.standardizedFileURL.resolvingSymlinksInPath()
        let 源 = 应用目录.standardizedFileURL.resolvingSymlinksInPath()
        guard !目录.pathComponents.starts(with: 源.pathComponents) else {
            throw 备份错误(说明: "请选择录音库以外的备份文件夹。")
        }
        guard try 目录.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw 备份错误(说明: "请选择可用的本地备份文件夹。")
        }
        return 目录
    }

    // 固定源文件的 inode。录音库与内容控制器以替换文件的方式保存，后续编辑不会改写快照。
    @MainActor
    static func 建快照(应用目录: URL, 索引: Data, 录音编号: [UInt32], 音频编号: Set<UInt32>, 创建时间: Date, 包含原始音频: Bool) throws -> Self {
        let 文件管理 = FileManager.default
        let 快照 = try 文件管理.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                     appropriateFor: 应用目录, create: true)
        do {
            try 文件管理.setAttributes([.posixPermissions: 0o700], ofItemAtPath: 快照.path)
            for 名称 in ["录音", "文字稿", "整理"] {
                try 文件管理.createDirectory(at: 快照.appendingPathComponent(名称), withIntermediateDirectories: false)
            }
            try 索引.write(to: 快照.appendingPathComponent("录音/录音索引.json"))
            let 待删标签 = 应用目录.appendingPathComponent("整理/pending-tag-deletion.json")
            guard !文件管理.fileExists(atPath: 待删标签.path) else {
                throw 备份错误(说明: "标签变更尚未保存完整，请完成后重试备份。")
            }
            for 编号 in 录音编号 {
                if 包含原始音频, 音频编号.contains(编号) {
                    for 路径 in ["录音/\(编号).ogg", "录音/\(编号).wav"] {
                        try 固定文件(路径, 应用目录: 应用目录, 快照: 快照, 可缺失: false)
                    }
                }
                for 路径 in ["文字稿/\(编号).json", "整理/\(编号).json"] {
                    try 固定文件(路径, 应用目录: 应用目录, 快照: 快照, 可缺失: true)
                }
            }
            return Self(快照: 快照, 创建时间: 创建时间, 包含原始音频: 包含原始音频)
        } catch {
            清理(快照)
            throw error
        }
    }

    private static func 固定文件(_ 路径: String, 应用目录: URL, 快照: URL, 可缺失: Bool) throws {
        let 源 = 应用目录.appendingPathComponent(路径)
        let 属性: URLResourceValues
        do {
            属性 = try 源.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        } catch let 错误 as CocoaError where 可缺失 && [.fileNoSuchFile, .fileReadNoSuchFile].contains(错误.code) {
            return
        }
        guard 属性.isRegularFile == true, 属性.isSymbolicLink == false else {
            throw 备份错误(说明: "录音库包含无法备份的文件：\(路径)")
        }
        try FileManager.default.linkItem(at: 源, to: 快照.appendingPathComponent(路径))
    }

    struct 发布位置: Codable {
        let 目标: URL
        let 创建时间: Date
        var 标识 = UUID()

        var 正式目录: URL {
            目标.appendingPathComponent("声笺备份-\(录音库备份.目录时间(创建时间))-\(标识.uuidString)", isDirectory: true)
        }

        var 临时目录: URL {
            目标.appendingPathComponent(".声笺备份-\(标识.uuidString).partial", isDirectory: true)
        }

        // 只有写完清单并校验过文件后，写入方才会原子发布到正式目录。
        func 核对是否发布() throws -> Bool {
            do {
                let 属性 = try 正式目录.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard 属性.isDirectory == true, 属性.isSymbolicLink == false,
                      录音库备份.是普通文件(正式目录.appendingPathComponent("manifest.json")) else {
                    throw 备份错误(说明: "无法确认上次自动备份的发布状态。")
                }
                return true
            } catch let 错误 as CocoaError where Self.不存在(错误) {
                do {
                    let 属性 = try 临时目录.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    if 属性.isDirectory == true && 属性.isSymbolicLink == false {
                        try FileManager.default.removeItem(at: 临时目录)
                    }
                } catch let 错误 as CocoaError where Self.不存在(错误) {
                    // 退出发生在建立临时目录之前。
                }
                return false
            }
        }

        private static func 不存在(_ 错误: CocoaError) -> Bool {
            [.fileNoSuchFile, .fileReadNoSuchFile].contains(错误.code)
        }
    }

    func 写入(目标: URL, 进度: @Sendable (Double) async -> Void) async throws -> URL {
        try await 写入(位置: .init(目标: 目标, 创建时间: 创建时间), 进度: 进度)
    }

    func 写入(位置: 发布位置, 进度: @Sendable (Double) async -> Void) async throws -> URL {
        let 文件管理 = FileManager.default
        defer { Self.清理(快照) }
        let 正式目录 = 位置.正式目录
        let 临时目录 = 位置.临时目录
        try 文件管理.createDirectory(at: 临时目录, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        var 已发布 = false
        defer { if !已发布 { Self.清理(临时目录) } }

        let 来源文件 = try ["录音", "文字稿", "整理"].flatMap { 名称 in
            try 文件管理.createDirectory(at: 临时目录.appendingPathComponent(名称), withIntermediateDirectories: false)
            return try 文件管理.contentsOfDirectory(at: 快照.appendingPathComponent(名称),
                                                  includingPropertiesForKeys: [.fileSizeKey])
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { (路径: "\(名称)/\($0.lastPathComponent)", 地址: $0,
                        大小: Int64(try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)) }
        }
        let 总字节 = 来源文件.reduce(Int64(0)) { $0 + $1.大小 } * 2
        var 已处理: Int64 = 0
        var 上次百分比 = 0
        var 文件列表: [文件] = []

        func 推进(_ 字节: Int) async {
            已处理 += Int64(字节)
            let 百分比 = min(99, Int(Double(已处理) / Double(max(1, 总字节)) * 100))
            if 百分比 != 上次百分比 {
                上次百分比 = 百分比
                await 进度(Double(百分比) / 100)
            }
        }

        for 来源 in 来源文件 {
            let 副本 = 临时目录.appendingPathComponent(来源.路径)
            guard 文件管理.createFile(atPath: 副本.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw 备份错误(说明: "无法创建备份文件：\(来源.路径)")
            }
            let 写入句柄 = try FileHandle(forWritingTo: 副本)
            let 源摘要: SHA256.Digest
            do {
                源摘要 = try await Self.读取(来源.地址, 写入: 写入句柄, 进度: 推进)
                try 写入句柄.synchronize()
            } catch {
                try? 写入句柄.close()
                throw error
            }
            try 写入句柄.close()
            let 副本摘要 = try await Self.读取(副本, 写入: nil, 进度: 推进)
            guard 源摘要 == 副本摘要 else {
                throw 备份错误(说明: "备份文件校验失败：\(来源.路径)")
            }
            文件列表.append(.init(路径: 来源.路径, 字节数: 来源.大小,
                                sha256: 源摘要.map { String(format: "%02x", $0) }.joined()))
        }
        let 编码器 = JSONEncoder()
        编码器.dateEncodingStrategy = .iso8601
        编码器.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let 数据 = try 编码器.encode(清单(格式版本: 2, 创建时间: 创建时间, 文件列表: 文件列表, 包含原始音频: 包含原始音频))
        try 数据.write(to: 临时目录.appendingPathComponent("manifest.json"), options: .atomic)
        try 文件管理.moveItem(at: 临时目录, to: 正式目录)
        已发布 = true
        return 正式目录
    }

    static func 移走超额备份(目标: URL, 保留份数: Int, 新备份: URL,
                           移到废纸篓: (URL) throws -> Void = {
                               try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
                           }) throws {
        precondition(保留份数 > 0)
        let 解码器 = JSONDecoder()
        解码器.dateDecodingStrategy = .iso8601
        let 前缀 = "声笺备份-"
        let 目录 = try FileManager.default.contentsOfDirectory(at: 目标,
                      includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        let 旧备份 = 目录.compactMap { 地址 -> (地址: URL, 时间: Date)? in
            let 名称 = 地址.lastPathComponent
            guard 名称 != 新备份.lastPathComponent, 名称.hasPrefix(前缀),
                  let 标识 = UUID(uuidString: String(名称.suffix(36))),
                  let 属性 = try? 地址.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  属性.isDirectory == true, 属性.isSymbolicLink == false else { return nil }
            let 清单地址 = 地址.appendingPathComponent("manifest.json")
            guard 是普通文件(清单地址),
                  let 数据 = try? Data(contentsOf: 清单地址),
                  let 清单 = try? 解码器.decode(录音库备份.清单.self, from: 数据),
                  清单.格式版本 == 1 || (清单.格式版本 == 2 && 清单.包含原始音频 != nil),
                  名称 == "\(前缀)\(目录时间(清单.创建时间))-\(标识.uuidString)",
                  清单.文件列表.contains(where: { $0.路径 == "录音/录音索引.json" }),
                  let 录音目录属性 = try? 地址.appendingPathComponent("录音").resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  录音目录属性.isDirectory == true, 录音目录属性.isSymbolicLink == false,
                  是普通文件(地址.appendingPathComponent("录音/录音索引.json")) else { return nil }
            return (地址, 清单.创建时间)
        }.sorted { 左, 右 in
            左.时间 == 右.时间
                ? 左.地址.lastPathComponent > 右.地址.lastPathComponent
                : 左.时间 > 右.时间
        }
        for 备份 in 旧备份.dropFirst(保留份数 - 1).reversed() {
            try 移到废纸篓(备份.地址)
        }
    }

    private static func 是普通文件(_ 地址: URL) -> Bool {
        guard let 属性 = try? 地址.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return 属性.isRegularFile == true && 属性.isSymbolicLink == false
    }

    private static func 目录时间(_ 时间: Date) -> String {
        时间.ISO8601Format().replacingOccurrences(of: ":", with: "-")
    }

    static func 读取(_ 地址: URL, 写入: FileHandle?, 进度: (Int) async -> Void) async throws -> SHA256.Digest {
        let 读取句柄 = try FileHandle(forReadingFrom: 地址)
        defer { try? 读取句柄.close() }
        var 校验 = SHA256()
        while let 数据 = try 读取句柄.read(upToCount: 1024 * 1024), !数据.isEmpty {
            try 写入?.write(contentsOf: 数据)
            校验.update(data: 数据)
            await 进度(数据.count)
        }
        return 校验.finalize()
    }

    private static func 清理(_ 地址: URL) {
        do { try FileManager.default.removeItem(at: 地址) }
        catch { 日志器.共享.取名("备份").用户("未能清理临时备份文件") }
    }
}
