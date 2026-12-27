import AVFoundation
import Foundation
import Observation

@MainActor @Observable
public final class 转录控制器 {
    public struct 段落: Codable, Sendable, Equatable {
        public let 开始帧: Int64
        public let 结束帧: Int64
        public var 文字: String?
    }

    public struct 主题: Codable, Sendable, Equatable {
        public struct 子段: Codable, Sendable, Equatable {
            public let start: Int
            public let title: String
        }

        public let start: Int
        public let title: String
        public let subtopics: [子段]?
    }

    public struct 文字稿: Codable, Sendable, Equatable {
        public struct 阅读块: Equatable, Sendable {
            public let 切片: Range<Int>
            public let 子标题: String?
        }

        public let 采样率: Double
        public var 段落列表: [段落]
        public fileprivate(set) var 主题列表: [主题]? = nil

        init(采样率: Double, 段落列表: [段落]) {
            self.采样率 = 采样率
            self.段落列表 = 段落列表
        }

        public var 阅读块列表: [阅读块] {
            guard let 主题列表, 主题列表.first?.start == 0 else { return 逐片阅读块 }
            var 结果: [阅读块] = []
            for (索引, 主题) in 主题列表.enumerated() {
                let 末尾 = 主题列表.dropFirst(索引 + 1).first?.start ?? 段落列表.count
                guard 主题.start < 末尾, 末尾 <= 段落列表.count else { return 逐片阅读块 }
                guard let 子段 = 主题.subtopics, !子段.isEmpty else {
                    结果.append(阅读块(切片: 主题.start..<末尾, 子标题: nil))
                    continue
                }
                guard 子段.first?.start == 主题.start else { return 逐片阅读块 }
                for (子段索引, 子) in 子段.enumerated() {
                    let 子段末尾 = 子段.dropFirst(子段索引 + 1).first?.start ?? 末尾
                    guard 子.start < 子段末尾, 子段末尾 <= 末尾 else { return 逐片阅读块 }
                    结果.append(阅读块(切片: 子.start..<子段末尾, 子标题: 子.title))
                }
            }
            return 结果
        }

        private var 逐片阅读块: [阅读块] {
            段落列表.indices.map { 阅读块(切片: $0..<($0 + 1), 子标题: nil) }
        }

        public var 有文字: Bool {
            段落列表.contains { 段 in
                guard let 文字 = 段.文字 else { return false }
                return !文字.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
        public func 就近文字段落帧(秒数: TimeInterval) -> Int64? {
            let 位置 = 秒数 * 采样率
            guard 位置.isFinite, 采样率 > 0 else { return nil }

            var 最近帧: Int64?
            var 最近距离 = Double.infinity
            for 段 in 段落列表 {
                guard let 文字 = 段.文字, !文字.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let 开始 = Double(段.开始帧), 结束 = Double(段.结束帧)
                if 开始 <= 位置 && 位置 < 结束 { return 段.开始帧 }
                let 距离 = max(开始 - 位置, 位置 - 结束)
                if 距离 < 最近距离 {
                    最近距离 = 距离
                    最近帧 = 段.开始帧
                }
            }
            return 最近帧
        }

        public var 已完成: Bool { 段落列表.allSatisfy { $0.文字 != nil } }
        public var 进度: Double { Double(段落列表.filter { $0.文字 != nil }.count) / Double(max(1, 段落列表.count)) }
    }

    public enum 状态: Equatable {
        case 转录中, 失败(String)
    }

    public private(set) var 文字稿列表: [UInt32: 文字稿] = [:] {
        didSet { 搜索版本 &+= 1 }
    }
    package private(set) var 搜索版本 = 0
    public private(set) var 任务列表: [UInt32: 文字稿] = [:]
    public private(set) var 请求过程: [UInt32: [String]] = [:]
    public private(set) var 状态列表: [UInt32: 状态] = [:]
    public private(set) var 正在分组: Set<UInt32> = []
    public private(set) var 分组错误: [UInt32: String] = [:]
    public private(set) var 已配置密钥 = false
    public private(set) var 密钥状态错误: String?
    private let 目录: URL
    var 恢复锁定 = false
    var 正在写内容: Bool { !执行中.isEmpty || !正在分组.isEmpty }

    func 载入恢复库(_ 新库: 转录控制器) {
        文字稿列表 = 新库.文字稿列表
        任务列表 = [:]
        请求过程 = [:]
        状态列表 = [:]
        分组错误 = [:]
    }

    public func 刷新密钥状态() {
        do {
            已配置密钥 = try 转录密钥.已保存() || 转录密钥.环境密钥 != nil
            密钥状态错误 = nil
        } catch {
            已配置密钥 = false
            密钥状态错误 = error.localizedDescription
        }
    }

    public func 保存密钥(_ 输入: String) throws {
        let 密钥 = 输入.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !密钥.isEmpty, !密钥.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw 转录错误("请输入有效的 DeepSeek API Key")
        }
        try 转录密钥.保存(密钥)
        已配置密钥 = true
        密钥状态错误 = nil
    }
    private var 执行中: [UInt32: Task<Void, Never>] = [:]

    public init(目录: URL) throws {
        self.目录 = 目录
        try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
        for 文件 in try FileManager.default.contentsOfDirectory(at: 目录, includingPropertiesForKeys: nil) {
            let 名称 = 文件.deletingPathExtension().lastPathComponent
            guard 文件.pathExtension == "json" else { continue }
            if let 编号 = UInt32(名称) {
                文字稿列表[编号] = try JSONDecoder().decode(文字稿.self, from: Data(contentsOf: 文件))
            } else if 名称.hasSuffix(".转录"), let 编号 = UInt32(名称.dropLast(3)) {
                任务列表[编号] = try JSONDecoder().decode(文字稿.self, from: Data(contentsOf: 文件))
                状态列表[编号] = .失败("上次转录未完成")
            }
        }
    }

    public func 开始(编号: UInt32, 音频: URL) {
        开始(编号: 编号, 音频: 音频, 读取密钥: 转录密钥.读取可用密钥, 识别: 识别)
    }

    @discardableResult
    func 开始(编号: UInt32, 音频: URL, 读取密钥: @escaping () throws -> String?,
            识别: @escaping (Data, String, UInt32) async throws -> String) -> Task<Void, Never>? {
        guard !恢复锁定, 执行中[编号] == nil else { return nil }
        if 任务列表[编号] == nil { 请求过程[编号] = nil }
        分组错误[编号] = nil
        记录("开始转录", 编号: 编号)
        状态列表[编号] = .转录中
        let 任务 = Task {
            defer { 执行中[编号] = nil }
            do {
                guard let 密钥 = try 读取密钥() else {
                    throw 转录错误("请先配置 DeepSeek API Key")
                }
                let 工作文件 = 文件(编号, 工作中: true)
                var 工作: 文字稿
                if let 已有 = 任务列表[编号] {
                    工作 = 已有
                } else {
                    工作 = try await Task.detached { try Self.建任务(音频) }.value
                    try Task.checkCancellation()
                    try 保存(工作, 到: 工作文件)
                    任务列表[编号] = 工作
                }
                记录("共 \(工作.段落列表.count) 段，已保存 \(工作.段落列表.filter { $0.文字 != nil }.count) 段", 编号: 编号)
                for 索引 in 工作.段落列表.indices where 工作.段落列表[索引].文字 == nil {
                    try Task.checkCancellation()
                    let 段 = 工作.段落列表[索引]
                    let 起点 = Double(段.开始帧) / 工作.采样率
                    let 终点 = Double(段.结束帧) / 工作.采样率
                    记录(String(format: "切片 %d · %.3f–%.3f 秒", 索引 + 1, 起点, 终点), 编号: 编号)
                    let 音频片段 = try await Task.detached { try Self.切片(音频, 段) }.value
                    try Task.checkCancellation()
                    工作.段落列表[索引].文字 = try await 识别(音频片段, 密钥, 编号)
                    try 保存(工作, 到: 工作文件)
                    任务列表[编号] = 工作
                    记录("已保存第 \(索引 + 1) 段结果", 编号: 编号)
                }
                let 保留旧稿 = !工作.有文字 && 文字稿列表[编号]?.有文字 == true
                if !保留旧稿 {
                    try 保存(工作, 到: 文件(编号, 工作中: false))
                    文字稿列表[编号] = 工作
                }
                try FileManager.default.removeItem(at: 工作文件)
                任务列表[编号] = nil
                if 保留旧稿 {
                    状态列表[编号] = .失败("本次未识别到文字")
                    记录("本次未识别到文字，已保留旧稿", 编号: 编号)
                } else {
                    状态列表[编号] = nil
                    记录(工作.有文字 ? "转录完成，已保存文字稿" : "请求完成，未识别到文字", 编号: 编号)
                }
            } catch {
                记录("转录失败 · \(error.localizedDescription)", 编号: 编号)
                状态列表[编号] = .失败(error.localizedDescription)
            }
        }
        执行中[编号] = 任务
        return 任务
    }

    public func 编辑(编号: UInt32, 段落: Int, 文字: String) throws {
        guard 执行中[编号] == nil, 任务列表[编号] == nil, var 稿 = 文字稿列表[编号],
              稿.段落列表.indices.contains(段落) else { throw 转录错误("当前文字稿无法编辑") }
        let 正文 = 文字.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !正文.isEmpty else { throw 转录错误("段落内容不能为空") }
        稿.段落列表[段落].文字 = 正文
        try 保存(稿, 到: 文件(编号, 工作中: false))
        文字稿列表[编号] = 稿
    }

    public func 生成主题(编号: UInt32) async {
        await 生成主题(编号: 编号, 请求: 整理服务.文字稿分组)
    }

    func 生成主题(编号: UInt32, 请求: ([段落]) async throws -> [主题]) async {
        guard !恢复锁定, !正在分组.contains(编号), 执行中[编号] == nil,
              任务列表[编号] == nil, let 原稿 = 文字稿列表[编号],
              原稿.已完成, 原稿.有文字 else { return }
        正在分组.insert(编号)
        分组错误[编号] = nil
        defer { 正在分组.remove(编号) }
        do {
            let 主题列表 = try await 请求(原稿.段落列表)
            try Task.checkCancellation()
            guard var 当前稿 = 文字稿列表[编号] else { return }
            guard 当前稿 == 原稿, 执行中[编号] == nil, 任务列表[编号] == nil else {
                throw 转录错误("文字稿已更新，请重新分组")
            }
            当前稿.主题列表 = 主题列表
            try 保存(当前稿, 到: 文件(编号, 工作中: false))
            文字稿列表[编号] = 当前稿
        } catch is CancellationError {
            return
        } catch {
            if 文字稿列表[编号] != nil { 分组错误[编号] = error.localizedDescription }
        }
    }

    func 正在处理(_ 编号: UInt32) -> Bool { 执行中[编号] != nil }

    func 清除内容(_ 编号: UInt32) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        try 清除录音文件(文件(编号, 工作中: false))
        try 清除录音文件(文件(编号, 工作中: true))
        文字稿列表[编号] = nil
        任务列表[编号] = nil
        请求过程[编号] = nil
        状态列表[编号] = nil
        分组错误[编号] = nil
    }

    private func 文件(_ 编号: UInt32, 工作中: Bool) -> URL {
        目录.appendingPathComponent(工作中 ? "\(编号).转录.json" : "\(编号).json")
    }

    private func 保存(_ 稿: 文字稿, 到 文件: URL) throws {
        guard !恢复锁定 else { throw 备份错误(说明: "正在恢复录音库。") }
        try JSONEncoder().encode(稿).write(to: 文件, options: .atomic)
    }

    nonisolated static func 建任务(_ 音频: URL) throws -> 文字稿 {
        let 文件 = try AVAudioFile(forReading: 音频)
        let 采样率 = 文件.fileFormat.sampleRate
        let 每帧字节数 = Double(文件.fileFormat.channelCount) * 2
        let 步长 = Int64(min(采样率 * 60, Double(8 * 1024 * 1024 - 44) / 每帧字节数))
        guard 步长 > 0, 文件.length > 0 else { throw 转录错误("录音为空") }
        return 文字稿(采样率: 采样率, 段落列表: stride(from: 0, to: 文件.length, by: Int(步长)).map {
            段落(开始帧: $0, 结束帧: min($0 + 步长, 文件.length), 文字: nil)
        })
    }

    nonisolated static func 切片(_ 音频: URL, _ 段: 段落) throws -> Data {
        let 文件 = try AVAudioFile(forReading: 音频, commonFormat: .pcmFormatInt16, interleaved: true)
        guard 段.开始帧 >= 0, 段.结束帧 > 段.开始帧, 段.结束帧 <= 文件.length else {
            throw 转录错误("录音长度与保存的切段边界不一致")
        }
        let 帧数 = AVAudioFrameCount(段.结束帧 - 段.开始帧)
        let 每批帧数 = min(帧数, 16_384)
        guard let 缓冲 = AVAudioPCMBuffer(pcmFormat: 文件.processingFormat, frameCapacity: 每批帧数) else {
            throw 转录错误("无法分配音频切片")
        }
        文件.framePosition = 段.开始帧
        let 声道 = UInt16(文件.processingFormat.channelCount)
        let 采样率 = UInt32(文件.processingFormat.sampleRate)
        let 字节数 = UInt32(帧数) * UInt32(声道) * 2
        var 数据 = Data("RIFF".utf8)
        func 写整数<T: FixedWidthInteger>(_ 值: T) {
            var 小端 = 值.littleEndian
            withUnsafeBytes(of: &小端) { 数据.append(contentsOf: $0) }
        }
        写整数(36 + 字节数)
        数据.append(contentsOf: "WAVEfmt ".utf8)
        写整数(UInt32(16))
        写整数(UInt16(1))
        写整数(声道)
        写整数(采样率)
        写整数(采样率 * UInt32(声道) * 2)
        写整数(声道 * 2)
        写整数(UInt16(16))
        数据.append(contentsOf: "data".utf8)
        写整数(字节数)
        数据.reserveCapacity(44 + Int(字节数))
        var 剩余 = 帧数
        // AVAudioFile 单次读取可能在容器边界提前返回，读到计划帧数才算完成。
        while 剩余 > 0 {
            try 文件.read(into: 缓冲, frameCount: min(剩余, 每批帧数))
            guard 缓冲.frameLength > 0, let 样本 = 缓冲.int16ChannelData?[0] else {
                throw 转录错误("录音长度与保存的切段边界不一致")
            }
            let 本批字节数 = Int(缓冲.frameLength) * Int(声道) * 2
            数据.append(UnsafeBufferPointer(start: UnsafeRawPointer(样本).assumingMemoryBound(to: UInt8.self), count: 本批字节数))
            剩余 -= 缓冲.frameLength
        }
        return 数据
    }

    private func 记录(_ 内容: String, 编号: UInt32) {
        请求过程[编号, default: []].append("\(Date.now.formatted(date: .omitted, time: .standard))  \(内容)")
    }

    private func 识别(_ 音频: Data, 密钥: String, 编号: UInt32) async throws -> String {
        struct 响应: Decodable { let text: String }
        let 边界 = UUID().uuidString
        var 请求 = URLRequest(url: URL(string: "https://api.deepseek.com/v1/tools/asr")!)
        请求.httpMethod = "POST"
        请求.timeoutInterval = 600
        请求.setValue("Bearer \(密钥)", forHTTPHeaderField: "Authorization")
        请求.setValue("multipart/form-data; boundary=\(边界)", forHTTPHeaderField: "Content-Type")
        var 正文 = Data("--\(边界)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"segment.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        正文.append(音频)
        正文.append(contentsOf: "\r\n--\(边界)--\r\n".utf8)
        记录("POST \(请求.url!.absoluteString) · multipart/form-data · file: segment.wav · \(音频.count) 字节", 编号: 编号)
        let 开始 = ContinuousClock.now
        let (数据, 返回) = try await URLSession.shared.upload(for: 请求, from: 正文)
        let 耗时 = 开始.duration(to: .now)
        let 状态码 = (返回 as? HTTPURLResponse).map { "HTTP \($0.statusCode)" } ?? "无 HTTP 状态"
        let 响应正文 = String(decoding: 数据, as: UTF8.self)
            .replacingOccurrences(of: 密钥, with: "[已隐藏]")
        记录("\(状态码) · 耗时 \(耗时.formatted())\n\(响应正文.isEmpty ? "（空响应正文）" : 响应正文)", 编号: 编号)
        guard let HTTP = 返回 as? HTTPURLResponse else { throw 转录错误("语音识别服务返回了无效响应") }
        guard HTTP.statusCode == 200 else { throw 转录错误("语音识别失败（HTTP \(HTTP.statusCode)）") }
        return try JSONDecoder().decode(响应.self, from: 数据).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct 转录错误: LocalizedError {
    let errorDescription: String?
    init(_ 说明: String) { errorDescription = 说明 }
}
