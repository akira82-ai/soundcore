import Foundation

/// 日志级别。三级全部落盘，级别只是行里的标记。
public enum 日志级别: String, Sendable {
    case 错误, 常规, 调试
}

/// 日志器自己出的错。
public struct 日志错误: Error, CustomStringConvertible, Sendable {
    public let 说明: String

    public init(_ 说明: String) { self.说明 = 说明 }

    public var description: String { 说明 }
}

/// 全局日志器：所有层都往这一处写，只留最近一天。第一读者是 AI，行里要能看出谁在什么时候做了什么。
///
/// 存法：目录里一天一个文件 `Soundcore-YYYY-MM-DD.log`，一行一条 `yyyy-MM-dd HH:mm:ss [级别] [来源] 内容`。
/// 清理：配置目录时清一次，运行中跨天换文件时再清一次。只留名字上的日期不早于昨天、修改时间又在 24 小时以内的文件。
///
/// 哪个线程都能调。目录、日期和文件句柄只在私有的串行队列上读写；每写一行都等它进了文件才返回，
/// 所以调用之后紧接着崩溃，这一行也在。时刻在调用线程上取，所以行里的时刻是调用那一刻。
/// 时钟和日历可以换，测试拿它们模拟跨天。
public final class 日志器: @unchecked Sendable {
    /// 全局一份。App 启动时先 配置(目录:)，再往里写。
    public static let 共享 = 日志器()

    /// 修改时间超过这么久的文件清掉。
    static let 保留时长: TimeInterval = 24 * 60 * 60
    static let 文件名前缀 = "Soundcore-"
    static let 文件名后缀 = ".log"
    /// 第二轮最早那一版日志是不带日期的单个文件，已经淘汰，见到就清。
    static let 无日期旧文件名 = "Soundcore.log"

    private let 队列 = DispatchQueue(label: "Soundcore.日志器")
    private let 时钟: @Sendable () -> Date
    private let 日历: Calendar

    // 下面三个只在 队列 上读写。
    private var 目录: URL?
    private var 当前日: String?
    private var 文件: FileHandle?

    public init(时钟: @escaping @Sendable () -> Date = { Date() }, 日历: Calendar = .current) {
        self.时钟 = 时钟
        self.日历 = 日历
    }

    /// 指定日志目录、打开今天的文件、清一次旧日志。nil 表示 ~/Library/Logs。
    /// 同一天再启动时文件已经在，只往后面追加。
    public func 配置(目录: URL?) throws {
        let 现在 = 时钟()
        try 队列.sync {
            let 目录 = 目录 ?? Self.默认目录
            try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
            self.目录 = 目录
            try 关掉旧文件()
            当前日 = nil
            _ = try 换到今天(现在, 来源: "日志")
            try 清理并记账(现在)
        }
    }

    /// 拿一个带来源的入口，各层各拿各的，比如 日志器.共享.取名("蓝牙")。
    public func 取名(_ 来源: String) -> 日志入口 {
        日志入口(来源: 来源, 日志器: self)
    }

    var 现在: Date { 时钟() }

    /// 从 开始 到现在过了多少毫秒，四舍五入。
    func 耗时毫秒(自 开始: Date) -> Int {
        max(0, Int((现在.timeIntervalSince(开始) * 1000).rounded()))
    }

    /// 记一行，进了文件才返回。没配置目录就有代码往里写，是调用顺序错了，直接崩，不悄悄丢行。
    func 记(_ 级别: 日志级别, 来源: String, 内容: String) {
        let 现在 = 时钟()
        队列.sync {
            let 换了日: Bool
            do {
                换了日 = try 换到今天(现在, 来源: 来源)
                try 落盘(级别, 来源: 来源, 内容: 内容, 时间: 现在)
            } catch {
                // 日志写不进去，就没有别的凭据能说明出了什么事，直接把原因暴露出来。
                fatalError("日志写入失败：\(error)")
            }
            // 先把调用方这一行记下，再清理。清理出了事，触发换日的这一行已经在文件里。
            if 换了日 {
                do { try 清理并记账(现在) } catch { fatalError("日志清理失败：\(error)") }
            }
        }
    }

    static var 默认目录: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
    }

    // MARK: 下面都只在 队列 上跑

    /// 到了新的一天就换文件。返回换没换。
    private func 换到今天(_ 现在: Date, 来源: String) throws -> Bool {
        guard let 目录 else { fatalError("日志器还没 配置(目录:) 就有代码往里写，来源：\(来源)") }
        let 今天 = 日期文本(现在)
        guard 今天 != 当前日 else { return false }
        try 关掉旧文件()
        try 打开(今天, 在: 目录)
        当前日 = 今天
        return true
    }

    /// 清一次旧日志，把清掉了谁记进当天的文件。
    private func 清理并记账(_ 现在: Date) throws {
        guard let 目录 else { throw 日志错误("还没配置日志目录，清理不了") }
        let 清掉的 = try 清理旧文件(现在, 在: 目录)
        try 落盘(.调试, 来源: "日志",
                内容: 清掉的.isEmpty ? "清理旧日志：没有要清的" : "清理旧日志：清掉 \(清掉的.joined(separator: "、"))",
                时间: 现在)
    }

    private func 关掉旧文件() throws {
        try 文件?.close()
        文件 = nil
    }

    private func 打开(_ 日: String, 在 目录: URL) throws {
        let 路径 = 目录.appendingPathComponent(Self.文件名前缀 + 日 + Self.文件名后缀)
        // 文件已经在就只往后面追加。createFile 会把已有文件清空，所以只在文件不存在时建。
        if !FileManager.default.fileExists(atPath: 路径.path) {
            guard FileManager.default.createFile(atPath: 路径.path, contents: nil) else {
                throw 日志错误("建不了日志文件：\(路径.path)")
            }
        }
        let 句柄 = try FileHandle(forWritingTo: 路径)
        try 句柄.seekToEnd()
        文件 = 句柄
    }

    /// 本日志器的文件里，只留名字上的日期不早于昨天、修改时间又在 24 小时以内的，其余清掉。认不出名字的不动。返回清掉的文件名。
    private func 清理旧文件(_ 现在: Date, 在 目录: URL) throws -> [String] {
        let 今天 = 日历.startOfDay(for: 现在)
        let 昨天 = 日历.date(byAdding: .day, value: -1, to: 今天)!
        var 清掉的: [String] = []
        let 键: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let 文件们 = try FileManager.default.contentsOfDirectory(at: 目录, includingPropertiesForKeys: Array(键))
        for 文件 in 文件们 {
            let 属性 = try 文件.resourceValues(forKeys: 键)
            // 只清普通文件。名字像日志、其实是目录或别的东西，不动：删目录会连里面的东西一起删。
            guard 属性.isRegularFile == true else { continue }
            let 名 = 文件.lastPathComponent
            if 名 == Self.无日期旧文件名 {
                清掉的.append(名)
                continue
            }
            guard let 那天 = Self.文件名里的日期(名, 日历: 日历) else { continue }
            guard let 修改时间 = 属性.contentModificationDate else {
                throw 日志错误("读不到日志文件的修改时间：\(名)")
            }
            // 按修改时间：超过 24 小时的清，昨天的也不例外。
            // 按名字：早于昨天的清，哪怕修改时间很新。
            // 名字上的日期在今天之后的，是时钟往回拨之前留下的，可能是几分钟前刚写的，所以只按修改时间清。
            let 留得下 = 那天 >= 昨天 && 现在.timeIntervalSince(修改时间) <= Self.保留时长
            if !留得下 { 清掉的.append(名) }
        }
        for 名 in 清掉的 {
            try FileManager.default.removeItem(at: 目录.appendingPathComponent(名))
        }
        return 清掉的.sorted()
    }

    private func 落盘(_ 级别: 日志级别, 来源: String, 内容: String, 时间: Date) throws {
        guard let 文件 else { throw 日志错误("今天的日志文件没打开") }
        let c = 日历.dateComponents([.year, .month, .day, .hour, .minute, .second], from: 时间)
        let 时刻 = String(format: "%04d-%02d-%02d %02d:%02d:%02d",
                          c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        let 行 = "\(时刻) [\(级别.rawValue)] [\(来源)] \(内容.压成一行)\n"
        try 文件.write(contentsOf: Data(行.utf8))
    }

    private func 日期文本(_ 日期: Date) -> String {
        let c = 日历.dateComponents([.year, .month, .day], from: 日期)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// `Soundcore-YYYY-MM-DD.log` 里那一天的开头。名字对不上、日期不合法，都返回 nil。
    static func 文件名里的日期(_ 名: String, 日历: Calendar) -> Date? {
        guard 名.hasPrefix(文件名前缀), 名.hasSuffix(文件名后缀) else { return nil }
        let 日期 = 名.dropFirst(文件名前缀.count).dropLast(文件名后缀.count)
        guard 日期.count == 10, 日期.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "-") }) else { return nil }
        let 段 = 日期.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard 段.count == 3, 段[0].count == 4, 段[1].count == 2, 段[2].count == 2,
              let 年 = Int(段[0]), let 月 = Int(段[1]), let 日 = Int(段[2]),
              let 那天 = 日历.date(from: DateComponents(year: 年, month: 月, day: 日)) else { return nil }
        // 2 月 30 日这种会被日历滚到下个月，滚过的就不认。
        let 回读 = 日历.dateComponents([.year, .month, .day], from: 那天)
        guard 回读.year == 年, 回读.month == 月, 回读.day == 日 else { return nil }
        return 那天
    }
}

private extension String {
    /// 换行写成字面的 \n，一条日志占一行。
    var 压成一行: String {
        replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
