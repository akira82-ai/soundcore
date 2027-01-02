import Foundation
import Testing
@testable import SoundcoreKit

@Test @MainActor func 删除关键事项落盘，并从待确认草稿移除同一条() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 稿目录 = 目录.appendingPathComponent("稿")
    let 整理目录 = 目录.appendingPathComponent("整理")
    try FileManager.default.createDirectory(at: 稿目录, withIntermediateDirectories: true)
    let 稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: "原稿")])
    try JSONEncoder().encode(稿).write(to: 稿目录.appendingPathComponent("1.json"))
    let 转录 = try 转录控制器(目录: 稿目录)
    let 整理 = try 整理控制器(目录: 整理目录) { _, _ in
        .init(摘要: nil, 待办列表: [
            .init(category: .行动, text: "发计划"),
            .init(category: .决定与约束, text: "仅一个团队")
        ])
    }
    let 键 = 整理控制器.键(1, .待办)
    await 整理.生成(键, 转录: 转录)
    try 整理.切换标签("试点", 于: 键)
    let 初始 = try #require(整理.结果列表[1]?.待办列表)
    整理.切换待办(1, 初始[0].id)
    整理.切换待办(1, 初始[1].id)
    await 整理.生成(键, 转录: 转录)
    #expect(整理.草稿列表[键]?.内容.待办列表?.last?.id == 初始[1].id)

    let 结果文件 = 整理目录.appendingPathComponent("1.json")
    let 临时路径 = 目录.appendingPathComponent("原结果")
    try FileManager.default.moveItem(at: 结果文件, to: 临时路径)
    try FileManager.default.createDirectory(at: 结果文件, withIntermediateDirectories: false)
    let 原整理版本 = 整理.搜索版本
    #expect(throws: (any Error).self) { try 整理.编辑待办(1, 初始[0].id, 正文: "写入失败的改动") }
    #expect(整理.结果列表[1]?.待办列表?.first?.正文 == 初始[0].正文)
    #expect(throws: (any Error).self) { try 整理.删除待办(1, 初始[1].id) }
    #expect(整理.结果列表[1]?.待办列表?.count == 2)
    #expect(整理.草稿列表[键]?.内容.待办列表?.count == 2)
    #expect(整理.搜索版本 == 原整理版本)
    try FileManager.default.removeItem(at: 结果文件)
    try FileManager.default.moveItem(at: 临时路径, to: 结果文件)

    try 整理.删除待办(1, 初始[1].id)
    #expect(整理.搜索版本 != 原整理版本)
    #expect(整理.草稿列表[键]?.内容.待办列表?.map(\.id) == [初始[0].id])
    整理.确认(键, 稿: 稿)
    let 重开 = try 整理控制器(目录: 整理目录)
    #expect(重开.结果列表[1]?.待办列表?.map(\.id) == [初始[0].id])
    #expect(重开.结果列表[1]?.待办列表?.map(\.完成) == [true])
    #expect(重开.标签(键) == ["试点"])

    try 整理.删除待办(1, 初始[0].id)
    #expect(整理.结果列表[1]?.待办列表 == [])
    #expect(整理.已有(键))
}

@Test @MainActor func 关键事项已有结果时逐项确认并保留手改勾选与标签() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 文字稿目录 = 目录.appendingPathComponent("稿")
    let 整理目录 = 目录.appendingPathComponent("整理")
    try FileManager.default.createDirectory(at: 文字稿目录, withIntermediateDirectories: true)
    let 稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: "初稿")])
    try JSONEncoder().encode(稿).write(to: 文字稿目录.appendingPathComponent("1.json"))
    let 转录 = try 转录控制器(目录: 文字稿目录)
    let 生成: (String, 整理控制器.类型) async throws -> 整理服务.产出 = { 正文, _ in
        let 邮件 = 整理服务.事项(category: .行动, text: "发邮件")
        return .init(摘要: 正文, 待办列表: 正文 == "初稿" ? [邮件] : [
            邮件, .init(category: .决定与约束, text: "试点仅覆盖一个团队"),
            .init(category: .未决问题, text: "培训安排何时确定")
        ])
    }
    let 整理 = try 整理控制器(目录: 整理目录, 请求: 生成)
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
    try 整理.编辑待办(1, 条.id, 正文: "  周五发邮件  ")
    #expect(整理.草稿列表[键]?.内容.待办列表?.first?.正文 == "周五发邮件")
    try 整理.编辑待办(1, 条.id, 正文: " \n ")
    let 首次重开 = try 整理控制器(目录: 整理目录, 请求: 生成)
    #expect(首次重开.结果列表[1]?.待办列表?.first?.正文 == "周五发邮件")
    #expect(首次重开.结果列表[1]?.待办列表?.first?.完成 == true)
    整理.保留(键)

    try 转录.编辑(编号: 1, 段落: 0, 文字: "修订稿")
    #expect(整理.已过期(键, 转录.文字稿列表[1]))
    await 首次重开.生成(键, 转录: 转录)
    #expect(首次重开.草稿列表[键]?.内容.待办列表?.first?.id == 条.id)
    #expect(首次重开.草稿列表[键]?.内容.待办列表?.first?.正文 == "周五发邮件")
    await 整理.生成(键, 转录: 转录)
    #expect(整理.结果列表[1]?.待办列表?.map(\.id) == [条.id])
    整理.保留(键, 稿: 转录.文字稿列表[1])
    #expect(整理.草稿列表[键] == nil)
    #expect(整理.已过期(键, 转录.文字稿列表[1]))
    await 整理.生成(键, 转录: 转录)
    let 候选 = try #require(整理.草稿列表[键]?.内容.待办列表)
    #expect(候选.first?.id == 条.id)
    #expect(候选.first?.正文 == "周五发邮件")
    let 新事项 = try #require(候选.first { $0.显示类别 == .决定与约束 })
    整理.确认(键, 稿: 转录.文字稿列表[1], 选中: [新事项.id])
    #expect(!整理.已过期(键, 转录.文字稿列表[1]))
    let 重开 = try 整理控制器(目录: 整理目录)
    #expect(重开.结果列表[1]?.待办列表?.map(\.完成) == [true, false])
    #expect(重开.结果列表[1]?.待办列表?.first?.id == 条.id)
    #expect(重开.结果列表[1]?.待办列表?.first?.正文 == "周五发邮件")
    #expect(重开.结果列表[1]?.待办列表?.map(\.显示类别) == [.行动, .决定与约束])
    #expect(重开.标签(键) == ["试点", "ＡＢ"])
    #expect(重开.标签(摘要键) == ["ＡＢ"])
    #expect(Set(重开.标签目录) == ["试点", "ＡＢ"])
}

@Test @MainActor func 关键事项零结果可重做并区分生成失败过期与确认写盘失败() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 稿目录 = 目录.appendingPathComponent("稿")
    let 整理目录 = 目录.appendingPathComponent("整理")
    try FileManager.default.createDirectory(at: 稿目录, withIntermediateDirectories: true)
    let 稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: "无事项")])
    try JSONEncoder().encode(稿).write(to: 稿目录.appendingPathComponent("1.json"))
    let 转录 = try 转录控制器(目录: 稿目录)
    let 整理 = try 整理控制器(目录: 整理目录) { 正文, _ in
        if 正文 == "失败" { throw 整理错误("模拟生成失败") }
        let 事项: [整理服务.事项] = 正文 == "无事项" ? [] : [.init(category: .行动, text: "发邮件")]
        return .init(摘要: nil, 待办列表: 事项)
    }
    let 键 = 整理控制器.键(1, .待办)
    #expect(!整理.已有(键))
    await 整理.生成(键, 转录: 转录)
    #expect(整理.已有(键))
    #expect(整理.结果列表[1]?.待办列表 == [])
    #expect(!整理.待整理(1, 稿).contains(.待办))

    try 转录.编辑(编号: 1, 段落: 0, 文字: "失败")
    await 整理.生成(键, 转录: 转录)
    #expect(整理.错误[键] == "模拟生成失败")
    #expect(整理.结果列表[1]?.待办列表 == [])

    try 转录.编辑(编号: 1, 段落: 0, 文字: "修订")
    await 整理.生成(键, 转录: 转录)
    #expect(整理.草稿列表[键]?.内容.待办列表?.count == 1)
    try 转录.编辑(编号: 1, 段落: 0, 文字: "再次修订")
    整理.确认(键, 稿: 转录.文字稿列表[1])
    #expect(整理.草稿列表[键] == nil)
    #expect(整理.错误[键] == "文字稿已变化，请重新生成")
    #expect(整理.结果列表[1]?.待办列表 == [])

    await 整理.生成(键, 转录: 转录)
    let 结果文件 = 整理目录.appendingPathComponent("1.json")
    let 原结果文件 = 目录.appendingPathComponent("原结果.json")
    try FileManager.default.moveItem(at: 结果文件, to: 原结果文件)
    try FileManager.default.createDirectory(at: 结果文件, withIntermediateDirectories: false)
    整理.确认(键, 稿: 转录.文字稿列表[1])
    #expect(整理.草稿列表[键]?.内容.待办列表?.count == 1)
    #expect(整理.结果列表[1]?.待办列表 == [])
    #expect(整理.错误[键] != nil)
    try FileManager.default.removeItem(at: 结果文件)
    try FileManager.default.moveItem(at: 原结果文件, to: 结果文件)
    整理.确认(键, 稿: 转录.文字稿列表[1])
    #expect(整理.结果列表[1]?.待办列表?.first?.正文 == "发邮件")
    #expect(整理.草稿列表[键] == nil)
    #expect(整理.错误[键] == nil)
}

@Test @MainActor func 摘要手改落盘，文字稿改动后生成仅预览并保留标签() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 稿目录 = 目录.appendingPathComponent("稿")
    let 整理目录 = 目录.appendingPathComponent("整理")
    try FileManager.default.createDirectory(at: 稿目录, withIntermediateDirectories: true)
    let 稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: "旧原话")])
    try JSONEncoder().encode(稿).write(to: 稿目录.appendingPathComponent("1.json"))
    let 转录 = try 转录控制器(目录: 稿目录)
    let 整理 = try 整理控制器(目录: 整理目录) { 正文, _ in
        if 正文 == "失败请求" { throw 整理错误("生成失败") }
        return .init(摘要: 正文, 待办列表: [])
    }
    let 键 = 整理控制器.键(1, .摘要)
    try 整理.保存摘要("首份手写摘要\n\n周五确认", 编号: 1, 稿: 稿)
    try 整理.保存摘要("无文字稿也能手写", 编号: 2, 稿: nil)
    try 整理.切换标签("试点", 于: 键)
    let 重开 = try 整理控制器(目录: 整理目录)
    #expect(重开.结果列表[1]?.摘要 == "首份手写摘要\n\n周五确认")
    #expect(重开.结果列表[2]?.摘要 == "无文字稿也能手写")
    #expect(!重开.已过期(键, 稿))

    let 原稿版本 = 转录.搜索版本
    try 转录.编辑(编号: 1, 段落: 0, 文字: "新版原话")
    #expect(转录.搜索版本 != 原稿版本)
    let 当前稿 = 转录.文字稿列表[1]
    #expect(录音匣控制器.搜索文字稿(转录.文字稿列表, 关键词: "新版原话")[1]?.开始帧 == 0)
    #expect(录音匣控制器.搜索文字稿(转录.文字稿列表, 关键词: "旧原话").isEmpty)
    #expect(整理.已过期(键, 当前稿))
    await 整理.生成(键, 转录: 转录)
    #expect(整理.草稿列表[键]?.内容.摘要 == "新版原话")
    #expect(整理.结果列表[1]?.摘要 == "首份手写摘要\n\n周五确认")
    try 整理.保存摘要("生成期间手改", 编号: 1, 稿: 当前稿)
    整理.保留(键, 稿: 当前稿)
    #expect(!整理.已过期(键, 当前稿))
    #expect(整理.结果列表[1]?.摘要 == "生成期间手改")

    await 整理.生成(键, 转录: 转录)
    try 转录.编辑(编号: 1, 段落: 0, 文字: "再次修改原话")
    let 最新稿 = 转录.文字稿列表[1]
    整理.确认(键, 稿: 最新稿)
    #expect(整理.草稿列表[键] == nil)
    #expect(整理.结果列表[1]?.摘要 == "生成期间手改")
    #expect(整理.错误[键] != nil)

    await 整理.生成(键, 转录: 转录)
    let 结果文件 = 整理目录.appendingPathComponent("1.json")
    let 原结果文件 = 目录.appendingPathComponent("原摘要.json")
    try FileManager.default.moveItem(at: 结果文件, to: 原结果文件)
    try FileManager.default.createDirectory(at: 结果文件, withIntermediateDirectories: false)
    整理.确认(键, 稿: 最新稿)
    #expect(整理.草稿列表[键]?.内容.摘要 == "再次修改原话")
    #expect(整理.结果列表[1]?.摘要 == "生成期间手改")
    #expect(整理.错误[键] != nil)
    try FileManager.default.removeItem(at: 结果文件)
    try FileManager.default.moveItem(at: 原结果文件, to: 结果文件)

    整理.确认(键, 稿: 最新稿)
    #expect(整理.结果列表[1]?.摘要 == "再次修改原话")
    #expect(整理.错误[键] == nil)
    #expect(整理.标签(键) == ["试点"])

    try 转录.编辑(编号: 1, 段落: 0, 文字: "失败请求")
    await 整理.生成(键, 转录: 转录)
    #expect(整理.错误[键] == "生成失败")
    #expect(整理.草稿列表[键] == nil)
    let 替换后重开 = try 整理控制器(目录: 整理目录)
    #expect(替换后重开.结果列表[1]?.摘要 == "再次修改原话")
    #expect(替换后重开.标签(键) == ["试点"])
}

@Test @MainActor func 标题候选按录音隔离，取消后可重试，失败保留在原录音() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    var 请求了: [String] = []
    let 整理 = try 整理控制器(目录: 目录, 请求标题: { 正文 in
        请求了.append(正文)
        if 正文 == "失败" { throw 整理错误("模拟失败") }
        return "建议：\(正文)"
    }) { _, _ in .init(摘要: nil, 待办列表: []) }
    func 文字稿(_ 文字: String) -> 转录控制器.文字稿 {
        .init(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: 文字)])
    }
    整理.生成标题(编号: 1, 稿: nil)
    #expect(整理.标题建议列表.isEmpty)
    整理.生成标题(编号: 1, 稿: 文字稿("取消"))
    #expect(整理.标题建议列表[1] == .生成中)
    整理.取消标题建议(编号: 1)
    整理.生成标题(编号: 1, 稿: 文字稿("重试"))
    整理.生成标题(编号: 2, 稿: 文字稿("失败"))
    let 截止 = ContinuousClock.now + .seconds(2)
    while 整理.标题建议列表.values.contains(.生成中), ContinuousClock.now < 截止 {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(整理.标题建议列表[1] == .候选("建议：重试"))
    #expect(整理.标题建议列表[2] == .失败("模拟失败"))
    #expect(Set(请求了) == ["重试", "失败"])
    整理.取消标题建议(编号: 1)
    #expect(整理.标题建议列表[1] == nil)
    #expect(整理.标题建议列表[2] == .失败("模拟失败"))
}

@Test @MainActor func 批量删除标签跨录音落盘并保留内容() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 文字稿目录 = 目录.appendingPathComponent("稿")
    let 整理目录 = 目录.appendingPathComponent("整理")
    try FileManager.default.createDirectory(at: 文字稿目录, withIntermediateDirectories: true)
    let 稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [.init(开始帧: 0, 结束帧: 1, 文字: "原稿")])
    for 编号 in [1, 2] {
        try JSONEncoder().encode(稿).write(to: 文字稿目录.appendingPathComponent("\(编号).json"))
    }
    let 转录 = try 转录控制器(目录: 文字稿目录)
    let 整理 = try 整理控制器(目录: 整理目录) { 正文, _ in
        .init(摘要: 正文, 待办列表: [.init(category: .行动, text: "发邮件")])
    }
    let 摘要 = 整理控制器.键(1, .摘要)
    let 待办 = 整理控制器.键(1, .待办)
    let 回收站摘要 = 整理控制器.键(2, .摘要)
    for 键 in [摘要, 待办, 回收站摘要] {
        await 整理.生成(键, 转录: 转录)
        try 整理.切换标签("ＡＢ", 于: 键)
    }
    try 整理.切换标签("空标签", 于: 摘要)
    try 整理.切换标签("空标签", 于: 摘要)
    try 整理.切换标签("保留", 于: 摘要)
    let 文字稿键 = 整理控制器.标签键(1, .文字稿)
    let 回收站文字稿键 = 整理控制器.标签键(2, .文字稿)
    #expect(throws: 整理错误.self) { try 整理.切换内容标签("ab", 于: 文字稿键, 稿: nil) }
    try 整理.切换内容标签("ab", 于: 文字稿键, 稿: 稿)
    try 整理.切换内容标签("ab", 于: 回收站文字稿键, 稿: 稿)
    #expect(整理.内容标签(文字稿键) == ["ＡＢ"])
    let 原待办 = 整理.结果列表[1]?.待办列表
    #expect(整理.标签关联计数(录音编号: [1], 文字稿: 转录.文字稿列表) == ["ab": 3, "保留": 1])
    #expect(整理.含标签的内容数(["ab", "保留"]) == 5)

    try 整理.删除标签(["ab", "空标签"])

    let 重开 = try 整理控制器(目录: 整理目录)
    #expect(重开.标签目录 == ["保留"])
    #expect(重开.标签(摘要) == ["保留"])
    #expect(重开.标签(待办).isEmpty)
    #expect(重开.标签(回收站摘要).isEmpty)
    #expect(重开.内容标签(文字稿键).isEmpty)
    #expect(重开.内容标签(回收站文字稿键).isEmpty)
    #expect(重开.结果列表[1]?.待办列表 == 原待办)
    #expect(重开.结果列表[2]?.摘要 == "原稿")
}

@Test func 关键事项接受三类和空列表并拒绝未知类别() throws {
    let 项目 = try 整理服务.解析关键事项("""
        {"items":[{"category":"行动","text":"发计划"},{"category":"决定与约束","text":"仅一个团队"},{"category":"未决问题","text":"是否扩大试点？"}]}
        """)
    #expect(项目.map(\.category) == [.行动, .决定与约束, .未决问题])
    #expect(try 整理服务.解析关键事项(#"{"items":[]}"#).isEmpty)
    #expect(throws: DecodingError.self) {
        try 整理服务.解析关键事项(#"{"items":[{"category":"其他","text":"发计划"}]}"#)
    }
}

@Test func 旧待办没有类别时保留勾选并显示在行动组() throws {
    let 原文 = #"{"id":"00000000-0000-0000-0000-000000000001","正文":"发邮件","完成":true}"#
    let 条 = try JSONDecoder().decode(整理控制器.待办.self, from: Data(原文.utf8))
    #expect(条.显示类别 == .行动)
    #expect(条.完成)
}
