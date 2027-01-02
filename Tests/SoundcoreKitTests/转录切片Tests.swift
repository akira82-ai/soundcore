import AVFoundation
import Foundation
import Testing
@testable import SoundcoreKit

@Test func 转录切片沿用帧边界且尾段是可读的PCM() throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 原声 = 目录.appendingPathComponent("原声.wav")
    let 采样率 = 16000
    let 设置: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 采样率,
        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16
    ]
    do {
        let 输出 = try AVAudioFile(forWriting: 原声, settings: 设置, commonFormat: .pcmFormatInt16, interleaved: true)
        let 音频 = try #require(AVAudioPCMBuffer(pcmFormat: 输出.processingFormat, frameCapacity: 960123))
        音频.frameLength = 960123
        let 样本 = try #require(音频.int16ChannelData?[0])
        for 帧 in 0..<960123 { 样本[帧] = 帧 < 960000 ? 2 : 123 }
        try 输出.write(from: 音频)
    }
    let 计划 = try 转录控制器.建任务(原声)
    #expect(计划.段落列表.map(\.开始帧) == [0, 960000])
    #expect(计划.段落列表.map(\.结束帧) == [960000, 960123])
    let 首段 = try #require(计划.段落列表.first)
    let 首片 = try 转录控制器.切片(原声, 首段)
    #expect(首片.count == 44 + 960000 * 2)
    #expect(Array(首片.suffix(2)) == [2, 0])
    let 尾段 = try #require(计划.段落列表.last)
    let 切片 = 目录.appendingPathComponent("尾段.wav")
    try 转录控制器.切片(原声, 尾段).write(to: 切片)
    let 输入 = try AVAudioFile(forReading: 切片, commonFormat: .pcmFormatInt16, interleaved: true)
    let 缓冲 = try #require(AVAudioPCMBuffer(pcmFormat: 输入.processingFormat, frameCapacity: 123))
    try 输入.read(into: 缓冲)
    #expect(输入.length == 123)
    #expect(缓冲.int16ChannelData?[0][0] == 123)
}

@Test func 播放定位覆盖两小时文字稿首尾和静音间隙() {
    let 分钟帧: Int64 = 60 * 16000
    let 段落 = (0..<120).map { 索引 in
        let 开始 = Int64(索引) * 分钟帧
        return 转录控制器.段落(开始帧: 开始, 结束帧: 开始 + 分钟帧, 文字: 索引 == 1 ? " " : "正文")
    }
    let 稿 = 转录控制器.文字稿(采样率: 16000, 段落列表: 段落)
    #expect(稿.就近文字段落帧(秒数: 0) == 0)
    #expect(稿.就近文字段落帧(秒数: 80) == 0)
    #expect(稿.就近文字段落帧(秒数: 90) == 0)
    #expect(稿.就近文字段落帧(秒数: 100) == 2 * 分钟帧)
    #expect(稿.就近文字段落帧(秒数: 180) == 3 * 分钟帧)
    #expect(稿.就近文字段落帧(秒数: 7200) == 119 * 分钟帧)
    let 空稿 = 转录控制器.文字稿(采样率: 16000, 段落列表: [段落[1]])
    #expect(空稿.就近文字段落帧(秒数: 80) == nil)
}

@Test @MainActor func 重启后保留旧稿和未完成转录的分段() throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: 目录) }

    let 旧段 = 转录控制器.段落(开始帧: 0, 结束帧: 16000, 文字: "旧稿")
    let 保存段 = 转录控制器.段落(开始帧: 0, 结束帧: 16000, 文字: "已保存的新段")
    let 待转录段 = 转录控制器.段落(开始帧: 16000, 结束帧: 32000, 文字: nil)
    let 旧稿 = 转录控制器.文字稿(采样率: 16000, 段落列表: [旧段])
    let 未完成任务 = 转录控制器.文字稿(采样率: 16000, 段落列表: [保存段, 待转录段])
    try JSONEncoder().encode(旧稿).write(to: 目录.appendingPathComponent("1.json"))
    try JSONEncoder().encode(未完成任务).write(to: 目录.appendingPathComponent("1.转录.json"))

    let 转录 = try 转录控制器(目录: 目录)
    #expect(转录.状态列表[1] == .失败("上次转录未完成"))
    #expect(转录.文字稿列表[1]?.段落列表.map(\.文字) == ["旧稿"])
    #expect(转录.任务列表[1]?.段落列表.map(\.文字) == ["已保存的新段", nil])
}

@Test func 主题只允许按原切片顺序覆盖全文() throws {
    let 有效 = #"{"topics":[{"start":0,"title":"同一主题","subtopics":[{"start":0,"title":"背景"},{"start":10,"title":"方案"}]},{"start":100,"title":"另一主题"},{"start":101,"title":"同一主题"}]}"#
    let 主题 = try 整理服务.解析主题(有效, 切片数: 120)
    #expect(主题.map(\.start) == [0, 100, 101])
    #expect(主题.first?.subtopics?.map(\.start) == [0, 10])

    for 无效 in [
        #"{"topics":[]}"#,
        #"{"topics":[{"start":1,"title":"漏掉首片"}]}"#,
        #"{"topics":[{"start":0,"title":"第一组"},{"start":0,"title":"重叠"}]}"#,
        #"{"topics":[{"start":0,"title":"第一组"},{"start":120,"title":"越界"}]}"#,
        #"{"topics":[{"start":0,"title":"第一组","subtopics":[{"start":0,"title":"背景"},{"start":3,"title":"越界"}]},{"start":3,"title":"第二组"}]}"#
    ] {
        #expect(throws: 整理错误.self) { try 整理服务.解析主题(无效, 切片数: 120) }
    }
}

@Test @MainActor func 主题分组保留原文定位且拒绝过期结果() async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let 转录 = try 转录控制器(目录: 目录)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 原稿 = 转录控制器.文字稿(采样率: 1, 段落列表: [
        .init(开始帧: 0, 结束帧: 60, 文字: "第一分钟"),
        .init(开始帧: 60, 结束帧: 120, 文字: "第二分钟")
    ])
    try JSONEncoder().encode(原稿).write(to: 目录.appendingPathComponent("1.json"))
    let 控制器 = try 转录控制器(目录: 目录)
    #expect(转录.文字稿列表.isEmpty)
    #expect(控制器.文字稿列表[1]?.主题列表 == nil)
    #expect(控制器.文字稿列表[1]?.阅读块列表.map(\.切片) == [0..<1, 1..<2])
    let 初次 = try 整理服务.解析主题(#"{"topics":[{"start":0,"title":"同一主题"}]}"#, 切片数: 2)
    await 控制器.生成主题(编号: 1) { _ in 初次 }
    let 重启 = try 转录控制器(目录: 目录)
    #expect(重启.文字稿列表[1]?.主题列表 == 初次)
    #expect(重启.文字稿列表[1]?.阅读块列表.map(\.切片) == [0..<2])
    #expect(重启.文字稿列表[1]?.段落列表 == 原稿.段落列表)
    #expect(重启.文字稿列表[1]?.就近文字段落帧(秒数: 75) == 60)
    #expect(录音匣控制器.搜索文字稿(重启.文字稿列表, 关键词: "第二分钟")[1]?.开始帧 == 60)

    try 控制器.编辑(编号: 1, 段落: 1, 文字: "编辑用于分组")
    let 更新 = try 整理服务.解析主题(#"{"topics":[{"start":0,"title":"新主题"}]}"#, 切片数: 2)
    await 控制器.生成主题(编号: 1) { 输入 in
        #expect(输入[1].文字 == "编辑用于分组")
        try 控制器.编辑(编号: 1, 段落: 1, 文字: "请求中再次编辑")
        return 更新
    }
    #expect(控制器.分组错误[1] != nil)
    #expect(控制器.文字稿列表[1]?.主题列表 == 初次)
    #expect(控制器.文字稿列表[1]?.段落列表[1].文字 == "请求中再次编辑")
    await 控制器.生成主题(编号: 1) { _ in throw 整理错误("服务失败") }
    #expect(控制器.分组错误[1] == "服务失败")
    #expect(控制器.文字稿列表[1]?.主题列表 == 初次)

    let 稿件路径 = 目录.appendingPathComponent("1.json")
    let 已保存 = 目录.appendingPathComponent("原稿.json")
    let 当前稿 = try #require(控制器.文字稿列表[1])
    try FileManager.default.moveItem(at: 稿件路径, to: 已保存)
    try FileManager.default.createDirectory(at: 稿件路径, withIntermediateDirectories: false)
    await 控制器.生成主题(编号: 1) { _ in 更新 }
    #expect(控制器.分组错误[1] != nil)
    #expect(控制器.文字稿列表[1] == 当前稿)
    #expect(try JSONDecoder().decode(转录控制器.文字稿.self, from: Data(contentsOf: 已保存)) == 当前稿)
}

@Test func 阅读块只在主题和要点边界换段() throws {
    let 段落列表 = (0..<7).map { 索引 -> 转录控制器.段落 in
        let 开始 = Int64(索引) * 60
        return 转录控制器.段落(开始帧: 开始, 结束帧: 开始 + 60, 文字: "第\(索引)片")
    }
    let 原稿 = 转录控制器.文字稿(采样率: 1, 段落列表: 段落列表)
    let 存档对象 = try JSONSerialization.jsonObject(with: JSONEncoder().encode(原稿))
    var 存档 = try #require(存档对象 as? [String: Any])
    存档["主题列表"] = [
        ["start": 0, "title": "分解工具", "subtopics": [
            ["start": 0, "title": "解释和举例"], ["start": 2, "title": "进一步说明"]
        ]],
        ["start": 5, "title": "滚动式规划"]
    ]
    let 稿 = try JSONDecoder().decode(转录控制器.文字稿.self, from: JSONSerialization.data(withJSONObject: 存档))
    #expect(稿.阅读块列表.map(\.切片) == [0..<2, 2..<5, 5..<7])
    #expect(稿.阅读块列表.map(\.子标题) == ["解释和举例", "进一步说明", nil])
    #expect(稿.段落列表 == 原稿.段落列表)
    #expect(稿.就近文字段落帧(秒数: 70) == 60)
}

@Test(arguments: [false, true]) @MainActor func 重转失败仅续传未保存片段，空结果保留旧稿(重启后续跑: Bool) async throws {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let 转录 = try 转录控制器(目录: 目录)
    defer { try? FileManager.default.removeItem(at: 目录) }
    let 原声 = 目录.appendingPathComponent("原声.wav")
    let 格式 = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8000, channels: 1, interleaved: true))
    do {
        let 输出 = try AVAudioFile(forWriting: 原声, settings: 格式.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let 缓冲 = try #require(AVAudioPCMBuffer(pcmFormat: 格式, frameCapacity: 8000))
        let 样本 = try #require(缓冲.int16ChannelData?[0])
        for 索引 in 0..<8000 { 样本[索引] = 0 }
        缓冲.frameLength = 8000
        for _ in 0..<61 { try 输出.write(from: 缓冲) }
    }
    let 编号: UInt32 = 1
    let 读取密钥 = { "测试值" }
    var 请求长度: [Int] = []

    let 首次 = try #require(转录.开始(编号: 编号, 音频: 原声, 读取密钥: 读取密钥) { _, _, _ in "原稿" })
    #expect(转录.状态列表[编号] == .转录中)
    #expect(转录.开始(编号: 编号, 音频: 原声, 读取密钥: 读取密钥) { _, _, _ in
        Issue.record("同一录音发起了重复请求")
        return ""
    } == nil)
    await 首次.value
    let 原稿 = try #require(转录.文字稿列表[编号])
    let 整理目录 = 目录.appendingPathComponent("整理")
    let 整理 = try 整理控制器(目录: 整理目录)
    let 标签键 = 整理控制器.标签键(编号, .文字稿)
    try 整理.切换内容标签("试点", 于: 标签键, 稿: 原稿)

    let 重转 = try #require(转录.开始(编号: 编号, 音频: 原声, 读取密钥: 读取密钥) { 数据, _, _ in
        请求长度.append(数据.count)
        if 请求长度.count == 2 { throw CocoaError(.fileReadUnknown) }
        return "已保存的新段"
    })
    #expect(转录.文字稿列表[编号] == 原稿)
    await 重转.value
    #expect(请求长度 == [960_044, 16_044])
    #expect(转录.文字稿列表[编号] == 原稿)
    #expect(转录.任务列表[编号]?.进度 == 0.5)

    let 续跑控制器 = 重启后续跑 ? try 转录控制器(目录: 目录) : 转录
    请求长度 = []
    let 重试 = try #require(续跑控制器.开始(编号: 编号, 音频: 原声, 读取密钥: 读取密钥) { 数据, _, _ in
        请求长度.append(数据.count)
        return "重试的新段"
    })
    await 重试.value
    #expect(请求长度 == [16_044])
    let 新稿 = try #require(续跑控制器.文字稿列表[编号])
    #expect(新稿.段落列表.map(\.文字) == ["已保存的新段", "重试的新段"])

    let 空结果 = try #require(续跑控制器.开始(编号: 编号, 音频: 原声, 读取密钥: 读取密钥) { _, _, _ in " " })
    await 空结果.value
    #expect(续跑控制器.状态列表[编号] == .失败("本次未识别到文字"))
    #expect(续跑控制器.任务列表[编号] == nil)
    #expect(续跑控制器.文字稿列表[编号] == 新稿)
    let 再启动 = try 转录控制器(目录: 目录)
    #expect(再启动.文字稿列表[编号] == 新稿)
    #expect(再启动.任务列表[编号] == nil)
    let 整理重开 = try 整理控制器(目录: 整理目录)
    #expect(整理重开.有效内容标签(标签键, 稿: 再启动.文字稿列表[编号]) == ["试点"])
    #expect(整理重开.待整理(编号, 再启动.文字稿列表[编号]) == [.摘要, .待办])
}
