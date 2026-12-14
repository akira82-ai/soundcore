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
