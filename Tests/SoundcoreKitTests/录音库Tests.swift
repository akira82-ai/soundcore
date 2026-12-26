import AVFoundation
import BeanKit
import Foundation
import Testing
@testable import SoundcoreKit

private let 编号: UInt32 = 1_794_449_364

@Test @MainActor func 待处理录音按列表顺序接着走并在末尾回绕() throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 索引 = """
    [
        {"编号": 1, "开始时间": 810000060, "时长": 40, "标记": []},
        {"编号": 2, "开始时间": 810000060, "时长": 50, "标记": []},
        {"编号": 3, "开始时间": 810000000, "时长": 30, "标记": []},
        {"编号": 4, "开始时间": 809999940, "时长": 40, "标记": []}
    ]
    """
    try Data(索引.utf8).write(to: 目录.appendingPathComponent("录音索引.json"))
    let 录音匣 = try 录音匣控制器(录音库: 本机录音库(目录: 目录))
    let 待处理: Set<UInt32> = [1, 3, 4]
    #expect(录音匣.下一条待处理(当前: 2, 按时长: false, 待处理编号: 待处理)?.id == 3)
    #expect(录音匣.下一条待处理(当前: 2, 按时长: true, 待处理编号: 待处理)?.id == 1)
    #expect(录音匣.下一条待处理(当前: 1, 按时长: true, 待处理编号: [3, 4])?.id == 4)
    #expect(录音匣.下一条待处理(当前: 4, 按时长: false, 待处理编号: [1, 3])?.id == 1)
    #expect(录音匣.下一条待处理(当前: 4, 按时长: false, 待处理编号: []) == nil)
}

private func 临时录音目录() throws -> URL {
    let 目录 = FileManager.default.temporaryDirectory.appendingPathComponent("录音库测试-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: 目录, withIntermediateDirectories: true)
    return 目录
}

/// 用完删掉。删不掉就记成测试问题，不悄悄放过。
private func 用完就删(_ 目录: URL) {
    // 中途为了模拟写失败加过的「不可改」标记，先拿掉，不然目录删不掉
    for 路 in [目录, 目录.appendingPathComponent("录音索引.json")] {
        try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: 路.path)
    }
    do { try FileManager.default.removeItem(at: 目录) }
    catch { Issue.record("临时目录删不掉：\(error)") }
}

@Test @MainActor func 收下后Ogg和WAV落盘，索引记着时长和标记，重新打开读得回来() async throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 库 = try 本机录音库(目录: 目录)
    #expect(库.已下载的录音().isEmpty)

    let 开始 = Date(timeIntervalSince1970: TimeInterval(编号))
    try await 库.收下(下载好的录音(编号: 编号, 开始时间: 开始, 时长: 0.06, 标记: [0.02], 音频: 真包.取(3).reduce(Data(), +)))
    #expect(库.已下载的录音() == [编号: 0.06])
    #expect(库.找条目(编号)?.标记 == [0.02])
    #expect(库.条目数 == 1)

    // Ogg 逐字节是装进容器的原帧；WAV 是 16 千赫
    let ogg = 目录.appendingPathComponent("\(编号).ogg"), wav = 目录.appendingPathComponent("\(编号).wav")
    try #expect(Data(contentsOf: ogg) == OggOpus.mux(packets: 真包.取(3)))
    try #expect(AVAudioFile(forReading: wav).fileFormat.sampleRate == 16_000)

    try 库.设置加星(true, 编号: 编号)
    let 录音匣 = 录音匣控制器(录音库: 库)
    try 录音匣.保存标题("  客户访谈   迁移试点  ", 编号: 编号)
    #expect(录音匣.分组(搜索: "迁移试点", 仅加星: false).first?.录音.first?.标题 == "客户访谈 迁移试点")
    #expect(录音匣.分组(搜索: String(编号), 仅加星: false).isEmpty)
    #expect(throws: 录音库错误.self) { try 录音匣.保存标题("  ", 编号: 编号) }

    // 重新打开，索引还在
    let 再开 = try 本机录音库(目录: 目录)
    #expect(再开.已下载的录音() == [编号: 0.06])
    #expect(再开.找条目(编号)?.标记 == [0.02])
    #expect(再开.列表.first?.录制时间 == 开始)
    #expect(再开.列表.first?.已加星 == true)
    #expect(再开.列表.first?.标题 == "客户访谈 迁移试点")

    // 同一条再收一次是覆盖，不是多一条
    try await 库.收下(下载好的录音(编号: 编号, 开始时间: 开始, 时长: 0.04, 标记: [], 音频: 真包.取(2).reduce(Data(), +)))
    #expect(库.条目数 == 1)
    #expect(库.已下载的录音() == [编号: 0.04])
    #expect(库.找条目(编号)?.标记 == [])
    #expect(库.列表.first?.已加星 == true)
    #expect(库.列表.first?.标题 == "客户访谈 迁移试点")
    try #expect(Data(contentsOf: ogg) == OggOpus.mux(packets: 真包.取(2)))
}

@Test @MainActor func 写不进去就抛出来，不留半个文件也不记进索引() async throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 库 = try 本机录音库(目录: 目录)
    // 目录设成不可改，新文件就建不出来
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: 目录.path)

    do {
        try await 库.收下(下载好的录音(编号: 编号, 开始时间: nil, 时长: 0.02, 标记: [], 音频: Data(真包.取(1)[0])))
        Issue.record("写不进去却没抛出来")
    } catch let 错 as 录音库错误 {
        #expect(错.说明.contains("录音 \(编号) 没存好"))
    }
    #expect(!FileManager.default.fileExists(atPath: 目录.appendingPathComponent("\(编号).ogg").path))
    #expect(!FileManager.default.fileExists(atPath: 目录.appendingPathComponent("\(编号).wav").path))
    #expect(库.已下载的录音().isEmpty)
}

@Test @MainActor func 索引写不进去也抛出来() async throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 库 = try 本机录音库(目录: 目录)
    try await 库.收下(下载好的录音(编号: 编号, 开始时间: nil, 时长: 0.02, 标记: [], 音频: Data(真包.取(1)[0])))
    // 索引文件设成不可改，原子写入替换不了它
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: 目录.appendingPathComponent("录音索引.json").path)

    do {
        try await 库.收下(下载好的录音(编号: 编号 + 1, 开始时间: nil, 时长: 0.02, 标记: [], 音频: Data(真包.取(1)[0])))
        Issue.record("索引写不进去却没抛出来")
    } catch let 错 as 录音库错误 {
        #expect(错.说明.contains("写不了录音索引"))
    }
    // 音频文件已经写下了，只是索引里没有：下次同步会发现这条「没下载过」，重新下一遍覆盖它
    #expect(FileManager.default.fileExists(atPath: 目录.appendingPathComponent("\(编号 + 1).ogg").path))
    #expect(库.已下载的录音().keys.sorted() == [编号])
}

@Test @MainActor func 索引读不懂就抛出来() throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    try Data("这不是索引".utf8).write(to: 目录.appendingPathComponent("录音索引.json"))
    do {
        _ = try 本机录音库(目录: 目录)
        Issue.record("索引读不懂却没抛出来")
    } catch let 错 as 录音库错误 {
        #expect(错.说明.contains("读不了录音索引"))
    }
}

@Test @MainActor func 旧索引按协议恢复日期，普通编号仍无日期() throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 旧索引 = """
    [{"编号":1794449364,"时长":1,"标记":[]},{"编号":42,"时长":2,"标记":[]}]
    """
    try Data(旧索引.utf8).write(to: 目录.appendingPathComponent("录音索引.json"))
    let 库 = try 本机录音库(目录: 目录)
    let 控制器 = 录音匣控制器(录音库: 库)
    let 分组 = 控制器.分组(搜索: "", 仅加星: false)
    #expect(分组.count == 2)
    #expect(分组.first?.录音.first?.录制时间 == Date(timeIntervalSince1970: 1794449364))
    #expect(分组.last?.日期 == .日期未知)
    #expect(控制器.分组(搜索: "42", 仅加星: false).first?.录音.map(\.id) == [42])
    #expect(控制器.分组(搜索: "", 仅加星: true).isEmpty)
}

@Test @MainActor func 录音按本地日期跨周跨月分组并计入搜索命中() throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 日期格式 = ISO8601DateFormatter()
    let 时间表 = [
        "2026-04-08T00:30:00+08:00", "2026-04-08T08:00:00+08:00",
        "2026-04-07T23:59:00+08:00", "2026-04-06T00:00:00+08:00",
        "2026-04-05T23:59:00+08:00", "2026-04-01T00:30:00+08:00",
        "2026-03-31T23:59:00+08:00", "2026-03-30T00:00:00+08:00",
        "2026-03-29T23:59:00+08:00",
    ]
    var 索引 = try 时间表.enumerated().map { 序号, 字串 -> [String: Any] in
        let 时间 = try #require(日期格式.date(from: 字串))
        return ["编号": 序号 + 1, "时长": 1, "标记": [], "开始时间": 时间.timeIntervalSinceReferenceDate]
    }
    索引.append(["编号": 10, "时长": 1, "标记": []])
    try JSONSerialization.data(withJSONObject: 索引).write(to: 目录.appendingPathComponent("录音索引.json"))
    let 控制器 = 录音匣控制器(录音库: try 本机录音库(目录: 目录))
    let 时区 = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let 八日 = try #require(日期格式.date(from: "2026-04-08T09:00:00+08:00"))
    let 分组 = 控制器.分组(搜索: "", 仅加星: false, 现在: 八日)
    #expect(分组.map(\.日期) == [.今天, .昨天, .本周, .本月, .更早, .日期未知])
    #expect(分组.map { $0.录音.map(\.编号) } == [[2, 1], [3], [4], [5, 6], [7, 8, 9], [10]])

    let 搜索组 = 控制器.分组(搜索: "录音 2", 仅加星: false, 现在: 八日, 时区: 时区,
                         补充匹配: { $0.编号 == 4 })
    #expect(搜索组.map(\.日期) == [.今天, .本周])
    #expect(搜索组.map { $0.录音.map(\.编号) } == [[2], [4]])

    let 一日 = try #require(日期格式.date(from: "2026-04-01T09:00:00+08:00"))
    let 月初分组 = 控制器.分组(搜索: "", 仅加星: false, 现在: 一日, 时区: 时区,
                           包含: { (6...9).contains($0.编号) })
    #expect(月初分组.map(\.日期) == [.今天, .昨天, .本周, .更早])
    #expect(月初分组.map { $0.录音.map(\.编号) } == [[6], [7], [8], [9]])
}

@Test @MainActor func 时长在同一结果内排序并保留筛选边界() throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 索引 = """
    [
        {"编号":1,"时长":30,"标记":[],"开始时间":100},
        {"编号":2,"时长":60,"标记":[],"开始时间":200,"已加星":true},
        {"编号":3,"时长":60,"标记":[],"开始时间":200,"已加星":true},
        {"编号":4,"时长":120,"标记":[],"开始时间":10,"已加星":true},
        {"编号":5,"时长":60,"标记":[]}
    ]
    """
    try Data(索引.utf8).write(to: 目录.appendingPathComponent("录音索引.json"))
    let 库 = try 本机录音库(目录: 目录)
    let 控制器 = 录音匣控制器(录音库: 库)

    #expect(控制器.按时长排序(搜索: "", 仅加星: false).map(\.编号) == [4, 2, 3, 5, 1])
    #expect(控制器.按时长排序(搜索: "录音 2", 仅加星: true, 包含: { $0.编号 != 3 },
                          补充匹配: { $0.编号 != 2 }).map(\.编号) == [4, 2])

    try 控制器.切换加星(try #require(库.找条目(4)))
    #expect(控制器.按时长排序(搜索: "", 仅加星: true).map(\.编号) == [2, 3])
    try 控制器.移入回收站([4])
    #expect(控制器.按时长排序(搜索: "", 仅加星: false).map(\.编号) == [2, 3, 5, 1])
    #expect(控制器.按时长排序(搜索: "", 仅加星: false, 已删除: true).map(\.编号) == [4])
    try 控制器.恢复([4])
    #expect(控制器.按时长排序(搜索: "", 仅加星: false).first?.编号 == 4)
}

@Test @MainActor func 回收站跨重启保留内容并阻止同步重新添加() async throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 库 = try 本机录音库(目录: 目录)
    let 录音 = 下载好的录音(编号: 编号, 开始时间: nil, 时长: 0.02, 标记: [], 音频: Data(真包.取(1)[0]))
    try await 库.收下(录音)
    try 库.设置标题("待恢复录音", 编号: 编号)
    try 库.移入回收站([编号])
    let 重开 = try 本机录音库(目录: 目录)
    let 控制器 = 录音匣控制器(录音库: 重开)
    #expect(控制器.分组(搜索: "待恢复", 仅加星: false).isEmpty)
    #expect(控制器.分组(搜索: "待恢复", 仅加星: false, 已删除: true).first?.录音.first?.id == 编号)
    #expect(重开.跳过同步(编号))
    try await 重开.收下(录音)
    try 重开.恢复([编号])
    #expect(重开.列表.first?.标题 == "待恢复录音")
    #expect(!重开.跳过同步(编号))
    try 重开.移入回收站([编号])

    #expect(throws: 录音库错误.self) {
        try 重开.彻底删除([编号]) { _ in throw 录音库错误("模拟内容清理失败") }
    }
    let 续清理 = try 本机录音库(目录: 目录)
    #expect(续清理.回收站.first?.删除 == .清理中)
    #expect(throws: 录音库错误.self) { try 续清理.恢复([编号]) }
    try 续清理.彻底删除([编号]) { _ in }
    let 清理后 = try 本机录音库(目录: 目录)
    try await 清理后.收下(录音)
    #expect(清理后.列表.isEmpty)
    #expect(清理后.回收站.isEmpty)
    #expect(清理后.跳过同步(编号))
    #expect(!FileManager.default.fileExists(atPath: 清理后.回听文件(编号: 编号).path))
    #expect(!FileManager.default.fileExists(atPath: 目录.appendingPathComponent("\(编号).ogg").path))
}

@Test @MainActor func 最近回听按实播时间跨重启恢复并跳过已结束或失效音频() async throws {
    let 目录 = try 临时录音目录()
    defer { 用完就删(目录) }
    let 库 = try 本机录音库(目录: 目录)
    let 控制器 = 录音匣控制器(录音库: 库)

    for id: UInt32 in [1, 2, 3] {
        try await 库.收下(.init(编号: id, 开始时间: nil, 时长: 0.06, 标记: [], 音频: 真包.取(3).reduce(Data(), +)))
    }
    #expect(控制器.最近回听(控制器.所有录音) == nil)

    let 音频A = try #require(本机录音库.回听进度.音频标识(文件: 控制器.回听文件(编号: 1)))
    let 音频B = try #require(本机录音库.回听进度.音频标识(文件: 控制器.回听文件(编号: 2)))
    let A = 本机录音库.回听进度(位置: 0.02, 时长: 0.06, 播放时间: .init(timeIntervalSince1970: 1), 音频: 音频A)
    let B = 本机录音库.回听进度(位置: 0.04, 时长: 0.06, 播放时间: .init(timeIntervalSince1970: 2), 音频: 音频B)
    try 控制器.保存回听进度(A, 编号: 1)
    try 控制器.保存回听进度(B, 编号: 2)

    let 重开 = 录音匣控制器(录音库: try 本机录音库(目录: 目录))
    #expect(重开.最近回听(重开.所有录音)?.录音.编号 == 2)
    #expect(重开.最近回听(重开.所有录音)?.进度 == B)
    try 重开.移入回收站([2])
    #expect(重开.最近回听(重开.所有录音)?.录音.编号 == 1)
    try 重开.恢复([2])
    #expect(重开.最近回听(重开.所有录音)?.录音.编号 == 2)

    let B已听完 = 本机录音库.回听进度(位置: 0.06, 时长: 0.06, 播放时间: .init(timeIntervalSince1970: 3), 音频: 音频B)
    try 重开.保存回听进度(B已听完, 编号: 2)
    try 重开.保存回听进度(B, 编号: 2)
    #expect(重开.最近回听(重开.所有录音)?.录音.编号 == 1)

    try Data("音频文件已被替换".utf8).write(to: 控制器.回听文件(编号: 1), options: .atomic)
    #expect(重开.最近回听(重开.所有录音) == nil)
}
