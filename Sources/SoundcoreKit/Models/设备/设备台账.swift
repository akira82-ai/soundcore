import Foundation

/// 设备控制器记在本机的两样东西：上次连上时录音豆里有哪些录音，哪些是本机让它删掉的。
/// 下次连上拿它比对：少了的、又不是本机删的，才报「上次在录音豆里的录音不见了」。
public struct 设备台账: Equatable, Sendable, Codable {
    public var 上次设备上的: Set<UInt32> = []
    public var 本机删过的: Set<UInt32> = []

    public init() {}

    /// 从文件读。文件不在就是空的；读不了、读不懂都抛出来。
    public init(文件: URL) throws {
        self.init()
        guard FileManager.default.fileExists(atPath: 文件.path) else { return }
        do { self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: 文件)) }
        catch { throw 台账错误("读不了设备台账 \(文件.path)：\(error)") }
    }

    public func 存(到 文件: URL) throws {
        do { try JSONEncoder().encode(self).write(to: 文件, options: .atomic) }
        catch { throw 台账错误("写不了设备台账 \(文件.path)：\(error)") }
    }
}

public struct 台账错误: Error, CustomStringConvertible, Sendable {
    public let 说明: String

    public init(_ 说明: String) { self.说明 = 说明 }

    public var description: String { 说明 }
}
