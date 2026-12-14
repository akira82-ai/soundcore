import Foundation
import Testing
@testable import SoundcoreKit

@Test @MainActor func 待办整理按文字稿版本选择直接更新或预览并保留勾选() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 文字稿目录 = 目录.appendingPathComponent("稿")
    let 整理目录 = 目录.appendingPathComponent("整理")
    try FileManager.default.createDirectory(at: 文字稿目录, withIntermediateDirectories: true)
    let 稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: "初稿")])
    try JSONEncoder().encode(稿).write(to: 文字稿目录.appendingPathComponent("1.json"))
    let 转录 = try 转录控制器(目录: 文字稿目录)
    let 整理 = try 整理控制器(目录: 整理目录) { 正文, _ in
        .init(摘要: 正文, 待办列表: 正文 == "初稿" ? ["发邮件"] : ["发邮件", "准备报价"])
    }
    let 键 = 整理控制器.键(1, .待办)
    await 整理.生成(键, 转录: 转录)
    let 摘要键 = 整理控制器.键(1, .摘要)
    await 整理.生成(摘要键, 转录: 转录)
    try 整理.切换标签("试点", 于: 键)
    try 整理.切换标签("试点", 于: 摘要键)
    try 整理.切换标签("试点", 于: 摘要键)
    try 整理.切换标签("ＡＢ", 于: 键)
    try 整理.切换标签("ab", 于: 摘要键)
    #expect(throws: 整理错误.self) { try 整理.切换标签("一二三四五六", 于: 键) }
    let 条 = try #require(整理.结果列表[1]?.待办列表?.first)
    整理.切换待办(1, 条.id)

    await 整理.生成(键, 转录: 转录)
    #expect(整理.草稿列表[键] != nil)
    整理.保留(键)

    try 转录.编辑(编号: 1, 段落: 0, 文字: "修订稿")
    #expect(整理.已过期(键, 转录.文字稿列表[1]))
    await 整理.生成(键, 转录: 转录)
    #expect(整理.草稿列表[键] == nil)
    #expect(!整理.已过期(键, 转录.文字稿列表[1]))
    let 重开 = try 整理控制器(目录: 整理目录)
    #expect(重开.结果列表[1]?.待办列表?.map(\.完成) == [true, false])
    #expect(重开.结果列表[1]?.待办列表?.first?.id == 条.id)
    #expect(重开.标签(键) == ["试点", "ＡＢ"])
    #expect(重开.标签(摘要键) == ["ＡＢ"])
    #expect(Set(重开.标签目录) == ["试点", "ＡＢ"])
}
