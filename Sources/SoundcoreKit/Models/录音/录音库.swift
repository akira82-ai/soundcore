import Observation
import BeanKit
import Foundation
import AVFoundation

/// 一条下载好、解了密的录音，交给录音库存起来。
public struct 下载好的录音: Sendable {
    /// 录音豆给的编号，就是开始录音那一刻的 Unix 秒。
    public let 编号: UInt32
    public let 开始时间: Date?
    /// 时长，秒。按每片 20 毫秒算。
    public let 时长: TimeInterval
    /// 重点标记，各是相对录音开头的秒数。录音豆上按键带的和电脑上点的都在这里。
    public let 标记: [TimeInterval]
    /// 解密后的裸 Opus 帧，每帧 160 字节。
    public let 音频: Data

    public init(编号: UInt32, 开始时间: Date?, 时长: TimeInterval, 标记: [TimeInterval], 音频: Data) {
        self.编号 = 编号
        self.开始时间 = 开始时间
        self.时长 = 时长
        self.标记 = 标记
        self.音频 = 音频
    }
}

/// 模型层的录音库。设备控制器只认这个协议，不关心录音怎么存；录音库和内容体系以后在这里接上。
@MainActor
public protocol 录音库: AnyObject {
    /// 已经在本机的录音：编号 → 时长（秒）。
    func 跳过同步(_ 编号: UInt32) -> Bool
    func 已下载的录音() -> [UInt32: TimeInterval]
    /// 存一条录音。存不下就抛出来，不能悄悄算成功。
    func 收下(_ 录音: 下载好的录音) async throws
}

public extension 录音库 {
    func 跳过同步(_ 编号: UInt32) -> Bool { false }
}

func 清除录音文件(_ 文件: URL) throws {
    do { try FileManager.default.removeItem(at: 文件) }
    catch let 错误 as CocoaError where 错误.code == .fileNoSuchFile { }
}

public struct 录音库错误: Error, CustomStringConvertible, Sendable {
    public let 说明: String

    public init(_ 说明: String) { self.说明 = 说明 }

    public var description: String { 说明 }
}

/// 最小的录音库：一个目录，每条录音一个 Ogg、一个 WAV，外加一份索引。
/// 只为让同步能走通，内容体系（#4）接手时再定最终的样子。
@MainActor @Observable
public final class 本机录音库: 录音库 {
    static let 索引文件名 = "录音索引.json"

    let 目录: URL
    private var 索引: [条目]
    private var 正在写入: Set<UInt32> = []
    private var 正在同步: Set<UInt32> = []
    var 正在存录音: Bool { !正在写入.isEmpty }
    var 恢复锁定 = false

    public enum 删除状态: String, Codable {
        case 回收站, 清理中, 已清理
    }

    package struct 回听进度: Codable, Equatable {
        package struct 音频标识: Codable, Equatable {
            let 文件系统: UInt64
            let 节点: UInt64
            let 大小: UInt64
            let 修改时间: Date

            package init?(文件: URL) {
                guard let 属性 = try? FileManager.default.attributesOfItem(atPath: 文件.path),
                      属性[.type] as? FileAttributeType == .typeRegular,
                      let 文件系统 = 属性[.systemNumber] as? NSNumber,
                      let 节点 = 属性[.systemFileNumber] as? NSNumber,
                      let 大小 = 属性[.size] as? NSNumber,
                      let 修改时间 = 属性[.modificationDate] as? Date else { return nil }
                self.文件系统 = 文件系统.uint64Value
                self.节点 = 节点.uint64Value
                self.大小 = 大小.uint64Value
                self.修改时间 = 修改时间
            }
        }

        package let 位置: TimeInterval
        package let 时长: TimeInterval
        package let 播放时间: Date
        package let 音频: 音频标识

        package init(位置: TimeInterval, 时长: TimeInterval, 播放时间: Date, 音频: 音频标识) {
            self.位置 = 位置
            self.时长 = 时长
            self.播放时间 = 播放时间
            self.音频 = 音频
        }

        package var 可续播: Bool {
            位置.isFinite && 时长.isFinite && 位置 > 0 && 位置 < 时长
        }
    }

    /// 编号、时长、标记。索引里一条录音一行。
    public struct 条目: Codable, Equatable, Identifiable {
        public var id: UInt32 { 编号 }
        public let 编号: UInt32
        public let 时长: TimeInterval
        public let 标记: [TimeInterval]
        public var 开始时间: Date? = nil
        public fileprivate(set) var 本地导入: Bool? = nil
        fileprivate var 原设备编号: UInt32? = nil
        public var 已加星: Bool? = nil
        public fileprivate(set) var 删除: 删除状态? = nil
        fileprivate var 自定义标题: String? = nil
        fileprivate var 缺少音频: Bool? = nil
        fileprivate(set) package var 回听进度: 本机录音库.回听进度? = nil

        fileprivate var 同步编号: UInt32? { 本地导入 == true ? nil : (原设备编号 ?? 编号) }

        public var 录制时间: Date? {
            开始时间 ?? 同步编号.flatMap { RemoteFile(id: $0, durationMs: 0).startDate }
        }

        fileprivate var 音频路径: [String] {
            本地导入 == true ? ["录音/\(编号).wav"] : ["录音/\(编号).ogg", "录音/\(编号).wav"]
        }

        public var 标题: String { 自定义标题 ?? "录音 \(编号)" }
    }

    func 回听文件(编号: UInt32) -> URL {
        目录.appendingPathComponent("\(编号).wav")
    }

    /// 建目录，读索引。目录建不出来、索引读不懂都抛出来。
    public init(目录: URL) throws {
        self.目录 = 目录
        do { try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true) }
        catch { throw 录音库错误("建不了录音目录 \(目录.path)：\(error)") }
        let 文件 = 目录.appendingPathComponent(Self.索引文件名)
        guard FileManager.default.fileExists(atPath: 文件.path) else { 索引 = []; return }
        do { 索引 = try JSONDecoder().decode([条目].self, from: Data(contentsOf: 文件)) }
        catch { throw 录音库错误("读不了录音索引 \(文件.path)：\(error)") }
    }

    /// 索引里有几条。
    var 条目数: Int { 索引.count }

    /// 某一条在索引里的样子，没有就是 nil。
    func 找条目(_ 编号: UInt32) -> 条目? { 索引.first { $0.编号 == 编号 } }

    public func 已下载的录音() -> [UInt32: TimeInterval] {
        Dictionary(索引.compactMap { 条目 in
            guard let 编号 = 条目.同步编号, 条目.缺少音频 != true else { return nil }
            return (编号, 条目.时长)
        }, uniquingKeysWith: { 前, _ in 前 })
    }

    public var 列表: [条目] { 索引.filter { $0.删除 == nil } }
    public var 回收站: [条目] { 索引.filter { $0.删除 == .回收站 || $0.删除 == .清理中 } }

    public func 跳过同步(_ 编号: UInt32) -> Bool { 索引.first { $0.同步编号 == 编号 }?.删除 != nil }

    func 移入回收站(_ 编号: Set<UInt32>) throws {
        try 更改索引 { 条目 in
            if 编号.contains(条目.编号), 条目.删除 == nil { 条目.删除 = .回收站 }
        }
    }

    func 恢复(_ 编号: Set<UInt32>) throws {
        guard !回收站.contains(where: { 编号.contains($0.编号) && $0.删除 == .清理中 }) else {
            throw 录音库错误("所选录音已开始彻底删除，请重试清理")
        }
        try 更改索引 { 条目 in
            if 编号.contains(条目.编号), 条目.删除 == .回收站 { 条目.删除 = nil }
        }
    }

    func 彻底删除(_ 编号: Set<UInt32>, 清除内容: (UInt32) throws -> Void) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        let 目标 = Set(回收站.map(\.编号)).intersection(编号)
        guard 正在写入.isDisjoint(with: 目标) else { throw 录音库错误("录音正在同步，请稍后重试") }
        try 更改索引 { 条目 in
            if 目标.contains(条目.编号) { 条目.删除 = .清理中 }
        }
        for id in 目标.sorted() {
            try 清除内容(id)
            try 清除录音文件(回听文件(编号: id))
            try 清除录音文件(目录.appendingPathComponent("\(id).ogg"))
            try 更新条目(id) { $0 = 条目(编号: id, 时长: 0, 标记: [], 删除: .已清理) }
        }
    }

    private func 更改索引(_ 修改: (inout 条目) -> Void) throws {
        var 新索引 = 索引
        for i in 新索引.indices { 修改(&新索引[i]) }
        guard 新索引 != 索引 else { return }
        try 存索引(新索引)
        索引 = 新索引
    }

    func 保存回听进度(_ 进度: 回听进度, 编号: UInt32) throws {
        guard !恢复锁定, let 条目 = 找条目(编号), 条目.删除 != .清理中, 条目.删除 != .已清理,
              进度.音频 == 回听进度.音频标识(文件: 回听文件(编号: 编号)) else { return }
        if let 原进度 = 条目.回听进度, 原进度.音频 == 进度.音频, 原进度.播放时间 >= 进度.播放时间 { return }
        try 更新条目(编号) { $0.回听进度 = 进度 }
    }

    func 清除回听进度(_ 预期: 回听进度, 编号: UInt32) throws {
        guard !恢复锁定, 找条目(编号)?.回听进度 == 预期 else { return }
        try 更新条目(编号) { $0.回听进度 = nil }
    }

    public func 设置加星(_ 已加星: Bool, 编号: UInt32) throws {
        try 更新条目(编号) { $0.已加星 = 已加星 }
    }

    public func 设置标题(_ 标题: String, 编号: UInt32) throws {
        let 标题 = 标题.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !标题.isEmpty else { throw 录音库错误("请输入录音标题") }
        try 更新条目(编号) { $0.自定义标题 = 标题 }
    }

    private func 更新条目(_ 编号: UInt32, _ 修改: (inout 条目) -> Void) throws {
        guard let 位置 = 索引.firstIndex(where: { $0.编号 == 编号 }) else {
            throw 录音库错误("找不到录音 \(编号)")
        }
        var 新索引 = 索引
        修改(&新索引[位置])
        guard 新索引[位置] != 索引[位置] else { return }
        try 存索引(新索引)
        索引 = 新索引
    }

    public func 收下(_ 录音: 下载好的录音) async throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        guard !跳过同步(录音.编号) else { return }
        guard 正在同步.insert(录音.编号).inserted else { throw 录音库错误("录音正在写入") }
        defer { 正在同步.remove(录音.编号) }
        let 旧条目 = 索引.first { $0.同步编号 == 录音.编号 }
        let 编号 = try 旧条目?.编号 ?? (找条目(录音.编号) != nil || 正在写入.contains(录音.编号)
            ? 分配本机编号() : 录音.编号)
        正在写入.insert(编号)
        defer { 正在写入.remove(编号) }
        // 写文件、解码 WAV 都费时间，放到后台做，不卡界面。
        let 目录 = self.目录
        try await Task.detached(priority: .utility) { try Self.写(录音, 编号: 编号, 到: 目录) }.value
        let 当前条目 = 找条目(编号)
        let 新条目 = 条目(编号: 编号, 时长: 录音.时长, 标记: 录音.标记,
                      开始时间: 录音.开始时间 ?? 当前条目?.开始时间,
                      原设备编号: 编号 == 录音.编号 ? nil : 录音.编号, 已加星: 当前条目?.已加星,
                      删除: 当前条目?.删除, 自定义标题: 当前条目?.自定义标题)
        var 新索引 = 索引
        if let 位置 = 新索引.firstIndex(where: { $0.编号 == 编号 }) { 新索引[位置] = 新条目 }
        else { 新索引.append(新条目) }
        // 先落盘再认账。写不进去就抛出来，内存里的索引还是旧的，和文件一致
        try 存索引(新索引)
        索引 = 新索引
    }

    private func 分配本机编号() throws -> UInt32 {
        let 已占用 = Set(索引.map(\.编号)).union(正在写入)
        var 编号 = UInt32.max
        while 已占用.contains(编号) {
            guard 编号 > 1 else { throw 录音库错误("没有可用的录音编号。") }
            编号 -= 1
        }
        return 编号
    }

    func 导入音频(_ 文件: URL, 录制时间: Date) async throws -> UInt32 {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        let 编号 = try 分配本机编号()
        正在写入.insert(编号)
        defer { 正在写入.remove(编号) }
        let 暂存 = 目录.appendingPathComponent(".导入-\(UUID().uuidString).wav")
        let 目标 = 回听文件(编号: 编号)
        var 已移动 = false
        do {
            let 时长 = try await Task.detached(priority: .utility) {
                try Self.转换导入音频(文件, 到: 暂存)
            }.value
            let 标题 = 文件.deletingPathExtension().lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            try FileManager.default.moveItem(at: 暂存, to: 目标)
            已移动 = true
            let 新索引 = 索引 + [条目(编号: 编号, 时长: 时长, 标记: [], 开始时间: 录制时间,
                                   本地导入: true, 自定义标题: 标题.isEmpty ? nil : 标题)]
            try 存索引(新索引)
            索引 = 新索引
            return 编号
        } catch {
            do { try 清除录音文件(已移动 ? 目标 : 暂存) }
            catch let 清理错误 { throw 录音库错误("\(error.localizedDescription)；清理导入文件失败：\(清理错误.localizedDescription)") }
            throw error
        }
    }

    nonisolated private static func 转换导入音频(_ 文件: URL, 到 目标: URL) throws -> TimeInterval {
        let 访问 = 文件.startAccessingSecurityScopedResource()
        defer { if 访问 { 文件.stopAccessingSecurityScopedResource() } }
        let 扩展名 = 文件.pathExtension.lowercased()
        guard ["mp3", "ogg", "wav"].contains(扩展名),
              try 文件.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw 录音库错误("请选择 MP3、OGG 或 WAV 音频文件。")
        }
        let 源 = try AVAudioFile(forReading: 文件, commonFormat: .pcmFormatInt16, interleaved: true)
        let 格式 = 源.processingFormat
        let 帧数 = 源.length
        let 每帧字节数 = Int64(格式.channelCount) * 2
        guard 帧数 > 0, 格式.sampleRate.isFinite, 格式.sampleRate > 0, 每帧字节数 > 0 else {
            throw 录音库错误("音频文件没有可用的录音内容。")
        }
        guard 帧数 <= (Int64(UInt32.max) - 4096) / 每帧字节数 else {
            throw 录音库错误("音频转成 WAV 后超过单个文件的大小上限。")
        }
        let 输出 = try AVAudioFile(forWriting: 目标, settings: 格式.settings,
                                 commonFormat: .pcmFormatInt16, interleaved: true)
        guard let 缓冲 = AVAudioPCMBuffer(pcmFormat: 格式, frameCapacity: 16_384) else {
            throw 录音库错误("无法分配音频导入缓冲。")
        }
        var 剩余 = 帧数
        while 剩余 > 0 {
            try 源.read(into: 缓冲, frameCount: AVAudioFrameCount(min(剩余, Int64(缓冲.frameCapacity))))
            guard 缓冲.frameLength > 0 else { throw 录音库错误("音频提前结束，文件可能不完整。") }
            try 输出.write(from: 缓冲)
            剩余 -= Int64(缓冲.frameLength)
        }
        return Double(帧数) / 格式.sampleRate
    }

    func 备份快照(应用目录: URL, 时间: Date, 包含原始音频: Bool = true) throws -> 录音库备份 {
        let 可备份 = 索引.filter { $0.删除 != .已清理 }
        let 编号 = 可备份.map(\.编号)
        let 有音频 = 可备份.filter { $0.缺少音频 != true }
        let 音频路径 = 包含原始音频 ? 有音频.flatMap(\.音频路径) : []
        let 音频编号 = Set(有音频.map(\.编号))
        guard !包含原始音频 || 正在写入.isDisjoint(with: 音频编号) else {
            throw 备份错误(说明: "录音正在同步写入，请稍后重试备份。")
        }
        guard !可备份.contains(where: { $0.删除 == .清理中 }) else {
            throw 备份错误(说明: "有录音尚未完成清理，请处理后重试备份。")
        }
        return try 录音库备份.建快照(应用目录: 应用目录, 索引: JSONEncoder().encode(索引),
                                  录音编号: 编号, 音频路径: 音频路径, 创建时间: 时间,
                                  包含原始音频: 包含原始音频 && (编号.isEmpty || !音频编号.isEmpty))
    }

    func 载入恢复库(_ 新库: 本机录音库) {
        索引 = 新库.索引
    }

    nonisolated static func 校验恢复索引(目录: URL, 路径: Set<String>, 含音频: Bool) throws {
        let 文件 = 目录.appendingPathComponent("录音/录音索引.json")
        var 条目列表 = try JSONDecoder().decode([条目].self, from: Data(contentsOf: 文件))
        guard Set(条目列表.map(\.编号)).count == 条目列表.count,
              !条目列表.contains(where: { $0.删除 == .清理中 }) else {
            throw 备份错误(说明: "备份录音索引包含重复录音或未完成的清理。")
        }
        var 预期: Set<String> = ["录音/录音索引.json"]
        for i in 条目列表.indices where 条目列表[i].删除 != .已清理 {
            let 编号 = 条目列表[i].编号
            for 内容 in ["文字稿/\(编号).json", "整理/\(编号).json"] where 路径.contains(内容) {
                预期.insert(内容)
            }
            if 含音频, 条目列表[i].缺少音频 != true {
                预期.formUnion(条目列表[i].音频路径)
            } else {
                条目列表[i].缺少音频 = true
            }
        }
        guard 预期 == 路径 else { throw 备份错误(说明: "备份文件与录音索引不匹配。") }
        if !含音频 { try JSONEncoder().encode(条目列表).write(to: 文件, options: .atomic) }
    }

    private func 存索引(_ 要存的: [条目]) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        let 文件 = 目录.appendingPathComponent(Self.索引文件名)
        do { try JSONEncoder().encode(要存的).write(to: 文件, options: .atomic) }
        catch { throw 录音库错误("写不了录音索引 \(文件.path)：\(error)") }
    }

    /// 写 Ogg 和 WAV。写坏了就把两个文件都清掉：留着半个，下次会以为这条已经存好了。
    nonisolated private static func 写(_ 录音: 下载好的录音, 编号: UInt32, 到 目录: URL) throws {
        let 帧 = OggOpus.frames(fromRaw: 录音.音频)
        let ogg = 目录.appendingPathComponent("\(编号).ogg")
        let wav = 目录.appendingPathComponent("\(编号).wav")
        do {
            try OggOpus.mux(packets: 帧).write(to: ogg, options: .atomic)
            try OpusDecoder.writeWAV(packets: 帧, to: wav)
        } catch {
            var 问题 = ["\(error)"]
            for 文件 in [ogg, wav] {
                do { try FileManager.default.removeItem(at: 文件) }
                catch let 删不掉 as CocoaError where 删不掉.code == .fileNoSuchFile { }
                catch { 问题.append("清不掉 \(文件.lastPathComponent)：\(error)") }
            }
            throw 录音库错误("录音 \(录音.编号) 没存好：\(问题.joined(separator: "；"))")
        }
    }
}
