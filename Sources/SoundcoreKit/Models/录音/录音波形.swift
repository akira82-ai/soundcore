import Accelerate
import AVFoundation
import Foundation

public enum 录音波形 {
    private enum 读取错误: Error {
        case 没有音频帧
        case 音频帧不完整
    }

    public static func 读取峰值(_ 路径: URL) async throws -> [Float] {
        let 任务 = Task.detached(priority: .utility) {
            try 分批读取(路径)
        }
        return try await withTaskCancellationHandler {
            try await 任务.value
        } onCancel: {
            任务.cancel()
        }
    }

    private static func 分批读取(_ 路径: URL) throws -> [Float] {
        try Task.checkCancellation()
        let 文件 = try AVAudioFile(forReading: 路径, commonFormat: .pcmFormatFloat32, interleaved: false)
        let 总帧数 = 文件.length
        guard 总帧数 > 0, 文件.processingFormat.channelCount > 0,
              let 缓冲 = AVAudioPCMBuffer(pcmFormat: 文件.processingFormat, frameCapacity: 16_384)
        else { throw 读取错误.没有音频帧 }

        let 格数 = min(192, 总帧数)
        let 每格帧数 = 总帧数 / 格数
        let 余数 = 总帧数 % 格数
        var 峰值: [Float] = []
        峰值.reserveCapacity(Int(格数))

        for 格 in 0..<格数 {
            var 剩余帧数 = 每格帧数 + (格 + 1) * 余数 / 格数 - 格 * 余数 / 格数
            var 该格峰值: Float = 0
            while 剩余帧数 > 0 {
                try Task.checkCancellation()
                try 文件.read(into: 缓冲, frameCount: AVAudioFrameCount(min(剩余帧数, Int64(缓冲.frameCapacity))))
                guard 缓冲.frameLength > 0, let 采样 = 缓冲.floatChannelData
                else { throw 读取错误.音频帧不完整 }
                for 声道 in 0..<Int(缓冲.format.channelCount) {
                    var 声道峰值: Float = 0
                    vDSP_maxmgv(采样[声道], 1, &声道峰值, vDSP_Length(缓冲.frameLength))
                    if 声道峰值.isFinite { 该格峰值 = max(该格峰值, min(1, 声道峰值)) }
                }
                剩余帧数 -= Int64(缓冲.frameLength)
            }
            峰值.append(该格峰值)
        }
        return 峰值
    }
}
