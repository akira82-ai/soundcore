import AVFoundation
import BeanKit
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

@Test @MainActor func 导入录音按导入时间排列并与设备编号和备份共存() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 包 = 真包.取(3)
    let WAV = 根.appendingPathComponent("发言.wav")
    let OGG = 根.appendingPathComponent("讨论.ogg")
    try OpusDecoder.writeWAV(packets: 包, to: WAV)
    try OggOpus.mux(packets: 包).write(to: OGG)
    let 现在 = Date(timeIntervalSince1970: 1_798_896_000)
    let 第一条 = try await 库.导入音频(WAV, 录制时间: 现在)
    let 第二条 = try await 库.导入音频(OGG, 录制时间: 现在.addingTimeInterval(1))
    #expect(库.已下载的录音().isEmpty)
    #expect(库.找条目(第一条)?.标题 == "发言")

    let 来自设备 = 下载好的录音(编号: 第一条, 开始时间: 现在, 时长: 0.06,
                             标记: [], 音频: 包.reduce(Data(), +))
    try await 库.收下(来自设备)
    #expect(库.已下载的录音() == [第一条: 0.06])
    #expect(库.列表.count == 3)
    let 录音匣 = 录音匣控制器(录音库: 库)
    let 今天 = try #require(录音匣.分组(搜索: "", 仅加星: false, 现在: 现在).first)
    #expect(今天.日期 == .今天)
    #expect(Array(今天.录音.prefix(2).map(\.编号)) == [第二条, 第一条])

    let 损坏文件 = 根.appendingPathComponent("损坏.wav")
    try Data("unknown".utf8).write(to: 损坏文件)
    await #expect(throws: (any Error).self) {
        try await 库.导入音频(损坏文件, 录制时间: 现在)
    }
    #expect(库.列表.count == 3)
    try #expect(!FileManager.default.contentsOfDirectory(atPath: 库.目录.path).contains { $0.hasPrefix(".导入-") })

    let 有音频 = try 库.备份快照(应用目录: 源, 时间: 现在)
    let 备份 = try await 有音频.写入(目标: 目标) { _ in }
    let 恢复 = 录音库恢复(应用目录: 源)
    let 备份条目 = try #require(录音库恢复.列出(目标).first { $0.目录.lastPathComponent == 备份.lastPathComponent })
    try await 恢复.暂存(备份条目) { _ in }
    let 再开 = try 本机录音库(目录: 恢复.新库.appendingPathComponent("录音"))
    #expect(再开.找条目(第二条)?.录制时间 == 现在.addingTimeInterval(1))
    #expect(再开.已下载的录音() == [第一条: 0.06])
    let 播放器 = try AVAudioPlayer(contentsOf: 再开.回听文件(编号: 第二条))
    #expect(播放器.duration > 0)
    let 工作 = try 转录控制器.建任务(再开.回听文件(编号: 第二条))
    let 切片 = try 转录控制器.切片(再开.回听文件(编号: 第二条), try #require(工作.段落列表.first))
    #expect(切片.count > 44)
    try 恢复.收尾()

    let 无音频 = try 库.备份快照(应用目录: 源, 时间: 现在, 包含原始音频: false)
    let 无音频备份 = try await 无音频.写入(目标: 目标) { _ in }
    let 无音频条目 = try #require(录音库恢复.列出(目标).first { $0.目录.lastPathComponent == 无音频备份.lastPathComponent })
    try await 恢复.暂存(无音频条目) { _ in }
    let 仅内容 = try 本机录音库(目录: 恢复.新库.appendingPathComponent("录音"))
    #expect(仅内容.找条目(第二条)?.标题 == "讨论")
    #expect(!FileManager.default.fileExists(atPath: 仅内容.回听文件(编号: 第二条).path))
    try 恢复.收尾()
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
    #expect(清单.包含原始音频 == true)
    #expect(!FileManager.default.fileExists(atPath: 快照.快照.path))

    let 无音频快照 = try 库.备份快照(应用目录: 源, 时间: .now, 包含原始音频: false)
    let 无音频备份 = try await 无音频快照.写入(目标: 目标) { _ in }
    let 无音频清单 = try 解码器.decode(录音库备份.清单.self, from: Data(contentsOf: 无音频备份.appendingPathComponent("manifest.json")))
    #expect(无音频清单.包含原始音频 == false)
    #expect(Set(无音频清单.文件列表.map(\.路径)) == ["录音/录音索引.json", "文字稿/1.json", "整理/1.json"])
    try #expect(FileManager.default.contentsOfDirectory(atPath: 无音频备份.appendingPathComponent("录音").path) == ["录音索引.json"])
    try #expect(Data(contentsOf: 无音频备份.appendingPathComponent("整理/1.json")) == 整理)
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

@Test(arguments: 备份控制器.频次.allCases)
@MainActor func 错过多个计划只补最新一次且重启后不重复(频次: 备份控制器.频次) async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 偏好名 = "备份测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    #expect(备份.当前配置.保留份数 == 5)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    配置.自动 = true
    配置.频次 = 频次
    配置.保留份数 = nil
    配置.不备份原始音频 = true
    let 日历 = 备份测试日历()
    let 起点 = try 备份测试时间("2026-12-25T10:00:00Z")
    try 备份.保存(配置, 现在: 起点, 日历: 日历)

    let 首次 = try #require(日历.date(byAdding: .day, value: 频次.rawValue,
                                      to: 日历.startOfDay(for: 起点))).addingTimeInterval(7200)
    备份.检查自动计划(现在: 首次.addingTimeInterval(-1), 日历: 日历)
    #expect(!备份.正在备份)
    let 未来 = try #require(日历.date(byAdding: .day, value: 频次.rawValue * 2, to: 首次))
    备份.检查自动计划(现在: 未来, 日历: 日历)
    #expect(备份.正在备份)
    备份.立即备份(不备份原始音频: false)
    备份.检查自动计划(现在: 未来, 日历: 日历)
    for _ in 0..<200 where 备份.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    guard case .成功(自动: true, 无原始音频: true, 清理提示: nil) = 备份.当前状态 else {
        Issue.record("补做自动备份没有成功：\(备份.当前状态)")
        return
    }
    let 再开 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    #expect(再开.当前配置.频次 == 频次)
    #expect(再开.当前配置.保留份数 == nil)
    #expect(再开.当前配置.不备份原始音频)
    再开.检查自动计划(现在: 未来, 日历: 日历)
    #expect(!再开.正在备份)
    #expect(再开.上次成功 == 备份.上次成功)
    try #expect(FileManager.default.contentsOfDirectory(atPath: 目标.path).count == 1)
}

@Test(arguments: [false, true])
@MainActor func 自动备份在发布前退出会补跑而发布后退出只补记(已发布: Bool) async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 偏好名 = "备份中断测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    let 重启偏好名 = "备份重启测试-\(UUID())"
    let 重启偏好 = try #require(UserDefaults(suiteName: 重启偏好名))
    defer {
        偏好.removePersistentDomain(forName: 偏好名)
        重启偏好.removePersistentDomain(forName: 重启偏好名)
    }
    let 键 = "本地录音库备份"
    let 日历 = 备份测试日历()
    let 到期 = try 备份测试时间("2026-12-25T02:00:00Z")
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    配置.自动 = true
    try 备份.保存(配置, 现在: 到期.addingTimeInterval(-60), 日历: 日历)

    // 读取真实执行过程中保存的值，重建两个中断时点的文件系统。
    备份.检查自动计划(现在: 到期, 日历: 日历)
    let 中断偏好 = try #require(偏好.dictionary(forKey: 键))
    let 记录 = try #require(中断偏好["待核对计划"] as? Data)
    struct 记录位置: Decodable { let 位置: 录音库备份.发布位置 }
    let 位置 = try PropertyListDecoder().decode(记录位置.self, from: 记录).位置
    for _ in 0..<200 where 备份.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    try #require(FileManager.default.fileExists(atPath: 位置.正式目录.path))

    if !已发布 {
        try FileManager.default.moveItem(at: 位置.正式目录, to: 位置.临时目录)
    }
    重启偏好.set(中断偏好, forKey: 键)
    let 重开 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 重启偏好)
    重开.检查自动计划(现在: 到期, 日历: 日历)
    #expect(重开.正在备份 == !已发布)
    for _ in 0..<200 where 重开.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(重开.上次成功 != nil)
    #expect(重启偏好.dictionary(forKey: 键)?["待核对计划"] == nil)
    #expect(FileManager.default.fileExists(atPath: 位置.正式目录.path) == 已发布)
    #expect(!FileManager.default.fileExists(atPath: 位置.临时目录.path))
    try #expect(FileManager.default.contentsOfDirectory(atPath: 目标.path).count == 1)
    重开.检查自动计划(现在: 到期, 日历: 日历)
    #expect(!重开.正在备份)
}

@Test @MainActor func 已开始的自动备份结束时保留更新后的计划() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 偏好名 = "备份计划变更测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 键 = "本地录音库备份"
    let 日历 = 备份测试日历()
    let 到期 = try 备份测试时间("2026-12-25T02:00:00Z")
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    配置.自动 = true
    try 备份.保存(配置, 现在: 到期.addingTimeInterval(-60), 日历: 日历)
    备份.检查自动计划(现在: 到期, 日历: 日历)
    try #require(备份.正在备份)
    let 修改时刻 = 到期.addingTimeInterval(60)
    配置.频次 = .每周
    配置.小时 = 3
    try 备份.保存(配置, 现在: 修改时刻, 日历: 日历)
    for _ in 0..<200 where 备份.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(备份.上次成功 != nil)
    #expect(偏好.dictionary(forKey: 键)?["已处理计划截至"] as? Date == 修改时刻)
    #expect(偏好.dictionary(forKey: 键)?["已处理计划日期"] == nil)
    #expect(备份.当前配置.频次 == .每周)
    #expect(备份.当前配置.小时 == 3)
}

private func 备份测试日历(_ 时区: TimeZone = .gmt) -> Calendar {
    var 日历 = Calendar(identifier: .gregorian)
    日历.timeZone = 时区
    return 日历
}

private func 备份测试时间(_ 文本: String) throws -> Date {
    try #require(ISO8601DateFormatter().date(from: 文本))
}

@Test @MainActor func 旧配置沿用每日时间且修改频次才重算日期() throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 偏好名 = "备份测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 配置键 = "本地录音库备份"
    let 旧截止 = try 备份测试时间("2026-12-23T06:15:00Z")
    偏好.set(["目录": 目标.path, "自动": true, "小时": 6, "分钟": 15, "已处理计划截至": 旧截止], forKey: 配置键)
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    #expect(配置.频次 == .每天 && 配置.小时 == 6 && 配置.分钟 == 15)
    let 日历 = 备份测试日历()
    try 备份.保存(配置, 现在: try 备份测试时间("2026-12-24T12:00:00Z"), 日历: 日历)
    #expect(偏好.dictionary(forKey: 配置键)?["已处理计划截至"] as? Date == 旧截止)

    配置.频次 = .每周
    try 备份.保存(配置, 现在: try 备份测试时间("2026-12-25T12:00:00Z"), 日历: 日历)
    let 每周起点 = try 备份测试时间("2026-12-25T00:00:00Z")
    #expect(偏好.dictionary(forKey: 配置键)?["计划起算日"] as? Date == 每周起点)
    配置.小时 = 8
    try 备份.保存(配置, 现在: try 备份测试时间("2026-12-26T12:00:00Z"), 日历: 日历)
    #expect(偏好.dictionary(forKey: 配置键)?["计划起算日"] as? Date == 每周起点)
    配置.频次 = .每三十天
    try 备份.保存(配置, 现在: try 备份测试时间("2026-12-27T12:00:00Z"), 日历: 日历)
    let 每月起点 = try 备份测试时间("2026-12-27T00:00:00Z")
    #expect(偏好.dictionary(forKey: 配置键)?["计划起算日"] as? Date == 每月起点)
    let 未到首次 = try 备份测试时间("2027-01-26T08:14:59Z")
    备份.检查自动计划(现在: 未到首次, 日历: 日历)
    #expect(!备份.正在备份)
}

@Test @MainActor func 夏令时跳过设定时间时补在可用时间且失败后换时区不重复() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 偏好名 = "备份测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    配置.自动 = true
    配置.频次 = .每周
    配置.分钟 = 30
    let 纽约 = try 备份测试日历(#require(TimeZone(identifier: "America/New_York")))
    let 芝加哥 = try 备份测试日历(#require(TimeZone(identifier: "America/Chicago")))
    try 备份.保存(配置, 现在: try 备份测试时间("2026-03-02T04:30:00Z"), 日历: 纽约)
    let 正式时间 = try 备份测试时间("2026-03-08T07:00:00Z")
    备份.检查自动计划(现在: 正式时间.addingTimeInterval(-1), 日历: 纽约)
    #expect(!备份.正在备份)
    try FileManager.default.removeItem(at: 目标)
    try Data().write(to: 目标)
    备份.检查自动计划(现在: 正式时间, 日历: 纽约)
    #expect(备份.正在备份)
    for _ in 0..<200 where 备份.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    guard case .失败 = 备份.当前状态 else {
        Issue.record("目标不可用时应显示失败")
        return
    }
    let 再开 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    再开.检查自动计划(现在: 正式时间.addingTimeInterval(3600), 日历: 芝加哥)
    #expect(!再开.正在备份)
    try FileManager.default.removeItem(at: 目标)
    try FileManager.default.createDirectory(at: 目标, withIntermediateDirectories: false)
    再开.立即备份(不备份原始音频: true)
    #expect(再开.正在备份)
    for _ in 0..<200 where 再开.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    guard case .成功(自动: false, 无原始音频: true, 清理提示: nil) = 再开.当前状态 else {
        Issue.record("恢复目录后手动重试应成功")
        return
    }
    try #expect(FileManager.default.contentsOfDirectory(atPath: 目标.path).count == 1)
}

@Test @MainActor func 超额时含音频和无音频共用份数并保留其他文件() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 文件管理 = FileManager.default
    let 现在 = Date.now
    var 发布目录: [URL] = []
    for 序号 in 0..<7 {
        let 快照 = try 库.备份快照(应用目录: 源, 时间: 现在.addingTimeInterval(Double(序号 - 7)),
                                包含原始音频: 序号.isMultiple(of: 2))
        发布目录.append(try await 快照.写入(目标: 目标) { _ in })
    }
    let 旧清单 = 发布目录[0].appendingPathComponent("manifest.json")
    var 旧清单内容 = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: 旧清单)) as? [String: Any])
    旧清单内容["格式版本"] = 1
    旧清单内容["包含原始音频"] = nil
    try JSONSerialization.data(withJSONObject: 旧清单内容).write(to: 旧清单, options: .atomic)
    let 其他 = 目标.appendingPathComponent("声笺备份-其他文件")
    let 仅模仿目录名 = 目标.appendingPathComponent(发布目录[0].lastPathComponent.replacingOccurrences(
        of: String(发布目录[0].lastPathComponent.suffix(36)), with: UUID().uuidString))
    let 半成品 = 目标.appendingPathComponent(".声笺备份-测试.partial")
    for 目录 in [其他, 仅模仿目录名, 半成品] {
        try 文件管理.createDirectory(at: 目录, withIntermediateDirectories: false)
    }
    let 链接 = 目标.appendingPathComponent(发布目录[1].lastPathComponent.replacingOccurrences(
        of: String(发布目录[1].lastPathComponent.suffix(36)), with: UUID().uuidString))
    try 文件管理.createSymbolicLink(at: 链接, withDestinationURL: 发布目录[1])

    let 新备份 = try #require(发布目录.last)
    var 移走: [String] = []
    try 录音库备份.移走超额备份(目标: 目标, 保留份数: 5, 新备份: 新备份) { 地址 in
        try 文件管理.moveItem(at: 地址, to: 根.appendingPathComponent(地址.lastPathComponent))
        移走.append(地址.lastPathComponent)
    }
    #expect(移走 == 发布目录.prefix(2).map(\.lastPathComponent))
    try #expect(Set(文件管理.contentsOfDirectory(atPath: 目标.path)) ==
                Set((Array(发布目录.suffix(5)) + [其他, 仅模仿目录名, 半成品, 链接]).map(\.lastPathComponent)))
}

@Test(arguments: [true, false])
@MainActor func 恢复备份覆盖现有库并重新载入内容(含音频: Bool) async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    let 音频 = 真包.取(1)[0]
    for id: UInt32 in [1, 2] {
        try await 库.收下(.init(编号: id, 开始时间: .now, 时长: 0.02, 标记: [], 音频: 音频))
    }
    try 库.设置标题("备份时标题", 编号: 1)
    try 库.移入回收站([2])
    let 稿 = 转录控制器.文字稿(采样率: 48_000, 段落列表: [.init(开始帧: 0, 结束帧: 960, 文字: "备份时文字")])
    try JSONEncoder().encode(稿).write(to: 源.appendingPathComponent("文字稿/1.json"))
    let 转录 = try 转录控制器(目录: 源.appendingPathComponent("文字稿"))
    let 整理 = try 整理控制器(目录: 源.appendingPathComponent("整理"))
    try 整理.保存摘要("备份时摘要", 编号: 1, 稿: 稿)
    try 整理.切换标签("试点", 于: .init(1, .摘要))
    let 文字稿键 = 整理控制器.标签键(1, .文字稿)
    try 整理.切换内容标签("试点", 于: 文字稿键, 稿: 稿)
    let 快照 = try 库.备份快照(应用目录: 源, 时间: .now, 包含原始音频: 含音频)
    let 备份地址 = try await 快照.写入(目标: 目标) { _ in }
    let 台账 = 源.appendingPathComponent("设备台账.json")
    let 设备 = try 设备控制器(蓝牙: 假蓝牙(), 录音库: 库, 台账文件: 台账)
    let 其他数据 = 源.appendingPathComponent("其他数据")
    try Data("保留".utf8).write(to: 其他数据)
    try await 库.收下(.init(编号: 3, 开始时间: .now, 时长: 0.02, 标记: [], 音频: 音频))
    try 转录.编辑(编号: 1, 段落: 0, 文字: "备份后文字")
    try 整理.保存摘要("备份后摘要", 编号: 1, 稿: 稿)
    try 整理.切换内容标签("试点", 于: 文字稿键, 稿: 稿)
    #expect(整理.内容标签(文字稿键).isEmpty)

    let 偏好名 = "恢复测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    try 备份.保存(配置)
    let 选择 = try #require(try await 备份.列出可恢复备份().first)
    #expect(选择.含音频 == 含音频)
    try await 备份.恢复(选择, 转录: 转录, 整理: 整理, 设备: 设备)

    #expect(备份.库版本 == 1)
    #expect(库.列表.map(\.标题) == ["备份时标题"])
    #expect(库.回收站.map(\.编号) == [2])
    #expect(库.跳过同步(2))
    #expect((库.已下载的录音()[1] != nil) == 含音频)
    #expect(转录.文字稿列表[1]?.段落列表[0].文字 == "备份时文字")
    #expect(整理.结果列表[1]?.摘要 == "备份时摘要")
    #expect(整理.标签(.init(1, .摘要)) == ["试点"])
    #expect(整理.有效内容标签(文字稿键, 稿: 转录.文字稿列表[1]) == ["试点"])
    let 重开 = try 整理控制器(目录: 源.appendingPathComponent("整理"))
    #expect(重开.内容标签(文字稿键) == ["试点"])
    let 文件管理 = FileManager.default
    #expect(文件管理.fileExists(atPath: 库.回听文件(编号: 1).path) == 含音频)
    #expect(!文件管理.fileExists(atPath: 库.回听文件(编号: 3).path))
    #expect(文件管理.fileExists(atPath: 备份地址.path))
    try #expect(Data(contentsOf: 其他数据) == Data("保留".utf8))

    if !含音频 {
        let 再备份 = try 库.备份快照(应用目录: 源, 时间: .now)
        #expect(!再备份.包含原始音频)
        _ = try await 再备份.写入(目标: 目标) { _ in }
        try await 库.收下(.init(编号: 1, 开始时间: .now, 时长: 0.02, 标记: [], 音频: 音频))
        #expect(库.已下载的录音()[1] != nil)
        #expect(库.列表.map(\.标题) == ["备份时标题"])
    }
}

@Test @MainActor func 校验损坏与换库中断都保留原库() async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    try await 库.收下(.init(编号: 1, 开始时间: .now, 时长: 0.02, 标记: [], 音频: 真包.取(1)[0]))
    try 库.设置标题("旧快照", 编号: 1)
    let 快照 = try 库.备份快照(应用目录: 源, 时间: .now)
    let 备份地址 = try await 快照.写入(目标: 目标) { _ in }
    try 库.设置标题("当前库", 编号: 1)
    let 选择 = try #require(录音库恢复.列出(目标).first)
    let 恢复 = 录音库恢复(应用目录: 源)

    let WAV = 备份地址.appendingPathComponent("录音/1.wav")
    let 完整 = try Data(contentsOf: WAV)
    var 损坏 = 完整
    损坏[损坏.startIndex] ^= 1
    try 损坏.write(to: WAV)
    await #expect(throws: 恢复校验错误.self) { try await 恢复.暂存(选择) { _ in } }
    try 恢复.收尾()
    try #expect(本机录音库(目录: 源.appendingPathComponent("录音")).列表.first?.标题 == "当前库")

    try 完整.write(to: WAV)
    try await 恢复.暂存(选择) { _ in }
    let 文件管理 = FileManager.default
    // 模拟进程在首个目录换入之后退出。启动恢复应该整库回滚。
    try 文件管理.moveItem(at: 源.appendingPathComponent("录音"), to: 恢复.旧库.appendingPathComponent("录音"))
    try 文件管理.moveItem(at: 恢复.新库.appendingPathComponent("录音"), to: 源.appendingPathComponent("录音"))
    try 备份控制器.处理上次恢复(应用目录: 源)
    try #expect(本机录音库(目录: 源.appendingPathComponent("录音")).列表.first?.标题 == "当前库")
    #expect(!文件管理.fileExists(atPath: 恢复.事务.path))
    #expect(文件管理.fileExists(atPath: 备份地址.path))
}

@Test(arguments: [true, false])
@MainActor func 手动备份使用当前音频选项但保留已保存的配置(本次跳过音频: Bool) async throws {
    let (根, 源, 目标, 库) = try 建测试库()
    defer { try? FileManager.default.removeItem(at: 根) }
    try await 库.收下(.init(编号: 1, 开始时间: .now, 时长: 0.02, 标记: [], 音频: 真包.取(1)[0]))

    let 偏好名 = "手动备份测试-\(UUID())"
    let 偏好 = try #require(UserDefaults(suiteName: 偏好名))
    defer { 偏好.removePersistentDomain(forName: 偏好名) }
    let 备份 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    var 配置 = 备份.当前配置
    配置.目录 = 目标.path
    配置.不备份原始音频 = !本次跳过音频
    try 备份.保存(配置)

    备份.立即备份(不备份原始音频: 本次跳过音频)
    for _ in 0..<200 where 备份.正在备份 { try await Task.sleep(for: .milliseconds(10)) }
    guard case .成功(自动: false, let 无原始音频, 清理提示: nil) = 备份.当前状态 else {
        Issue.record("手动备份没有成功：\(备份.当前状态)")
        return
    }
    #expect(无原始音频 == 本次跳过音频)
    let 归档 = try #require(try await 备份.列出可恢复备份().first)
    #expect(归档.含音频 == !本次跳过音频)
    for 文件 in ["录音/1.ogg", "录音/1.wav"] {
        #expect(FileManager.default.fileExists(atPath: 归档.目录.appendingPathComponent(文件).path) == !本次跳过音频)
    }
    let 重新打开 = 备份控制器(录音库: 库, 应用目录: 源, 偏好: 偏好)
    #expect(重新打开.当前配置.不备份原始音频 == 配置.不备份原始音频)
}
