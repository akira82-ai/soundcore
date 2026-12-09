import Foundation
import Testing
@testable import SoundcoreKit

/// 测试用的日历：固定 UTC，不受这台机器的时区影响。
var 测试日历: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
}

func 这一天(_ 年: Int, _ 月: Int, _ 日: Int, _ 时: Int = 0, _ 分: Int = 0, _ 秒: Int = 0) -> Date {
    测试日历.date(from: DateComponents(year: 年, month: 月, day: 日, hour: 时, minute: 分, second: 秒))!
}

/// 可以手拨的时钟。
final class 假时钟: @unchecked Sendable {
    var 现在: Date

    init(_ 现在: Date) { self.现在 = 现在 }

    func 拨到(_ 时刻: Date) { 现在 = 时刻 }
    func 走(_ 秒数: TimeInterval) { 现在 = 现在.addingTimeInterval(秒数) }
}

/// 每个测试一间自己的临时目录，不碰真实的日志目录。
struct 日志临时目录 {
    let 目录: URL
    let 时钟: 假时钟
    let 日志器: 日志器

    /// 建目录，按 先放 摆好文件，再配置日志器（等于启动一次）。
    init(现在: Date, 先放: [(名: String, 修改时间: Date)] = []) throws {
        目录 = FileManager.default.temporaryDirectory
            .appendingPathComponent("日志器测试-\(UUID().uuidString)", isDirectory: true)
        let 时钟 = 假时钟(现在)
        self.时钟 = 时钟
        日志器 = SoundcoreKit.日志器(时钟: { 时钟.现在 }, 日历: 测试日历)
        try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
        for 文件 in 先放 { try 放(文件.名, 修改时间: 文件.修改时间) }
        try 日志器.配置(目录: 目录)
    }

    /// 测完删掉整个目录。删不掉就记成测试问题，不悄悄放过。
    func 用完就删() {
        do { try FileManager.default.removeItem(at: 目录) }
        catch { Issue.record("临时目录删不掉：\(error)") }
    }

    func 文件(_ 名: String) -> URL { 目录.appendingPathComponent(名) }

    func 读(_ 名: String = "Soundcore-2026-12-09.log") throws -> String {
        try String(contentsOf: 文件(名), encoding: .utf8)
    }

    func 还在(_ 名: String) -> Bool { FileManager.default.fileExists(atPath: 文件(名).path) }

    /// 造一个文件，修改时间也指定。
    func 放(_ 名: String, 修改时间: Date) throws {
        try Data("旧日志\n".utf8).write(to: 文件(名))
        try FileManager.default.setAttributes([.modificationDate: 修改时间], ofItemAtPath: 文件(名).path)
    }
}

struct 测试错误: Error, CustomStringConvertible {
    let description: String
}

/// 把文件内容按行拆开，去掉末尾换行留下的空行。
func 拆行(_ 文本: String) -> [String] {
    文本.split(separator: "\n").map(String.init)
}
