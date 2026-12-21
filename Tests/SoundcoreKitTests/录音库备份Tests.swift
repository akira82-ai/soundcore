import Foundation
import Testing
@testable import SoundcoreKit

@MainActor
private func 建测试库() throws -> (根: URL, 源: URL, 目标: URL, 库: 本机录音库) {
    let 根 = FileManager.default.temporaryDirectory.appendingPathComponent("录音库备份测试-\(UUID())")
    let 源 = 根.appendingPathComponent("Soundcore")
    let 目标 = 根.appendingPathComponent("备份")
    for 目录 in [目标, 源.appendingPathComponent("整理"), 源.appendingPathComponent("文字稿")] {
        try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
    }
    return (根, 源, 目标, try 本机录音库(目录: 源.appendingPathComponent("录音")))
}

@Test @MainActor func 备份固定索引和已保存内容保留回收站与已清理记录() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    for 编号: UInt32 in [1, 2, 3] {
        try await 库.收下(.init(编号: 编号, 开始时间: .now, 时长: 0.02, 标记: [0.01], 音频: 真包.取(1)[0]))
    }
    try 库.设置标题("备份前标题", 编号: 1)
    try 库.设置加星(true, 编号: 1)
    try 库.移入回收站([2, 3])
    try 库.彻底删除([3]) { _ in }
    let 文字稿 = Data(#"{"正文":"备份前文字稿"}"#.utf8)
    let 整理 = Data(#"{"摘要":"已保存","摘要标签":["标签"],"待办列表":[{"正文":"待办","已完成":true}]}"#.utf8)
    try 文字稿.write(to: 源.appendingPathComponent("文字稿/1.json"), options: .atomic)
    try 整理.write(to: 源.appendingPathComponent("整理/1.json"), options: .atomic)
    for 排除 in ["设备台账.json", "日志.log", "文字稿/1.转录.json"] {
        try Data().write(to: 源.appendingPathComponent(排除))
    }

    let 快照 = try 库.备份快照(应用目录: 源, 时间: .now)
    try 库.设置标题("备份中修改标题", 编号: 1)
    try Data("备份中改稿".utf8).write(to: 源.appendingPathComponent("文字稿/1.json"), options: .atomic)
    let 备份 = try await 快照.写入(目标: 目标) { _ in }
    for 音频 in ["1.ogg", "1.wav", "2.ogg", "2.wav"] {
        let 原件 = try Data(contentsOf: 源.appendingPathComponent("录音/\(音频)"))
        try #expect(Data(contentsOf: 备份.appendingPathComponent("录音/\(音频)")) == 原件)
    }
    try #expect(Data(contentsOf: 备份.appendingPathComponent("文字稿/1.json")) == 文字稿)
    try #expect(Data(contentsOf: 备份.appendingPathComponent("整理/1.json")) == 整理)
    let 打开索引 = try 本机录音库(目录: 备份.appendingPathComponent("录音"))
    #expect(打开索引.列表.first?.标题 == "备份前标题")
    #expect(打开索引.列表.first?.已加星 == true)
    #expect(打开索引.列表.first?.标记 == [0.01])
    #expect(打开索引.回收站.map(\.编号) == [2])
    #expect(打开索引.找条目(3)?.删除 == .已清理)

    let 解码器 = JSONDecoder()
    解码器.dateDecodingStrategy = .iso8601
    let 清单 = try 解码器.decode(录音库备份.清单.self, from: Data(contentsOf: 备份.appendingPathComponent("manifest.json")))
    #expect(Set(清单.文件列表.map(\.路径)) == [
        "录音/录音索引.json", "录音/1.ogg", "录音/1.wav", "录音/2.ogg", "录音/2.wav", "文字稿/1.json", "整理/1.json"
    ])
    #expect(!FileManager.default.fileExists(atPath: 快照.快照.path))
}

@Test @MainActor func 写入失败清除半成品并保留旧备份() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 旧快照 = try 库.备份快照(应用目录: 源, 时间: .now)
    let 旧备份 = try await 旧快照.写入(目标: 目标) { _ in }
    let 新快照 = try 库.备份快照(应用目录: 源, 时间: .now)
    try FileManager.default.removeItem(at: 新快照.快照.appendingPathComponent("文字稿"))

    await #expect(throws: (any Error).self) {
        try await 新快照.写入(目标: 目标) { _ in }
    }
    try #expect(FileManager.default.contentsOfDirectory(atPath: 目标.path) == [旧备份.lastPathComponent])
    #expect(FileManager.default.fileExists(atPath: 旧备份.appendingPathComponent("manifest.json").path))
    #expect(!FileManager.default.fileExists(atPath: 新快照.快照.path))
    #expect(throws: 备份错误.self) {
        try 录音库备份.检查目标(源.appendingPathComponent("录音"), 应用目录: 源)
    }
}

@Test @MainActor func 错过多个每日计划只补最新一次且重启后不重复() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 偏好名 = "备份测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    配置.自动 = true
    try 备份.保存(配置)

    let 未来 = Date.now.addingTimeInterval(3 * 24 * 3600)
    备份.检查每日计划(现在: 未来)
    #expect(备份.正在备份)
    备份.立即备份()
    备份.检查每日计划(现在: 未来)
    for _ in 0..<200 where 备份.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    guard case .成功(自动: true) = 备份.当前状态 else {
        Issue.record("补做自动备份没有成功：\(备份.当前状态)")
        return
    }
    let 再开 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    再开.检查每日计划(现在: 未来)
    #expect(!再开.正在备份)
    #expect(再开.上次成功 == 备份.上次成功)
    try #expect(FileManager.default.contentsOfDirectory(atPath: 目标.path).count == 1)
}
