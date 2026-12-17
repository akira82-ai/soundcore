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
