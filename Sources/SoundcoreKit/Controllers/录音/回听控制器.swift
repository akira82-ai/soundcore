import AVFoundation
import Foundation
import Observation

@MainActor @Observable
public final class 回听控制器 {
    private var 播放器: AVAudioPlayer?
    public private(set) var 正在播放 = false
    public private(set) var 位置: TimeInterval = 0
    public private(set) var 错误: String?
    package private(set) var 实际播放: (位置: TimeInterval, 时间: Date)?
    private var 上次实播位置: TimeInterval = 0

    public init() {}

    public var 时长: TimeInterval { 播放器?.duration ?? 0 }
    public var 已就绪: Bool { 播放器 != nil && 时长 > 0 }
    public var 当前位置: TimeInterval {
        guard 正在播放, let 播放器 else { return 位置 }
        return 播放器.isPlaying ? 播放器.currentTime : 时长
    }

    public func 暂停() {
        guard let 播放器, 正在播放 else { return }
        位置 = 当前位置
        记录实播(位置)
        播放器.pause()
        正在播放 = false
    }

    public func 定位标记(_ 秒数: TimeInterval) {
        暂停()
        定位(秒数)
    }

    public func 更新播放进度() async {
        guard 正在播放, let 播放器 else { return }
        while 播放器.isPlaying {
            do { try await Task.sleep(for: .milliseconds(100)) }
            catch { return }
            guard !Task.isCancelled, 正在播放 else { return }
            if 播放器.isPlaying {
                位置 = 播放器.currentTime
                记录实播(位置)
            }
        }
        guard !Task.isCancelled, 正在播放 else { return }
        位置 = 时长
        记录实播(位置)
        正在播放 = false
    }

    public func 打开(_ 文件: URL) {
        guard 播放器 == nil else { return }
        do {
            let 音频 = try AVAudioPlayer(contentsOf: 文件)
            guard 音频.duration.isFinite, 音频.duration > 0 else {
                错误 = "无法读取这条录音的音频。"
                return
            }
            播放器 = 音频
            错误 = nil
        } catch {
            播放器 = nil
            错误 = FileManager.default.fileExists(atPath: 文件.path)
                ? "无法读取这条录音的音频。"
                : "找不到这条录音的音频文件。"
        }
    }

    public func 切换播放() {
        guard let 播放器 else { return }
        if 正在播放 {
            暂停()
        } else {
            if 位置 >= 时长 { 定位(0) }
            上次实播位置 = 位置
            正在播放 = 播放器.play()
            if !正在播放 {
                self.播放器 = nil
                错误 = "无法播放这条录音。"
            }
        }
    }

    public func 定位(_ 秒数: TimeInterval) {
        guard let 播放器, 秒数.isFinite else { return }
        if 正在播放 { 记录实播(当前位置) }
        位置 = min(max(0, 秒数), 时长)
        播放器.currentTime = 位置
        上次实播位置 = 位置
    }

    private func 记录实播(_ 新位置: TimeInterval) {
        guard 新位置 > 上次实播位置 else { return }
        上次实播位置 = 新位置
        实际播放 = (新位置, .now)
    }
}
