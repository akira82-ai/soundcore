import AppKit
import Sparkle
import SwiftUI

@MainActor
final class 版本更新控制器: NSObject, ObservableObject, NSApplicationDelegate, SPUUserDriver, SPUUpdaterDelegate {
    enum 状态: Equatable {
        case 当前版本, 检查中, 已是最新版, 发现新版(String), 下载中, 校验中, 待安装, 安装中, 失败(String)
    }

    @Published private(set) var 当前状态: 状态 = .当前版本
    @Published private(set) var 可检查 = false
    @Published private(set) var 自动检查 = false
    @Published private(set) var 下载百分比: Int?
    let 版本号 = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private var 更新器: SPUUpdater?
    private var 下载操作: ((SPUUserUpdateChoice) -> Void)?
    private var 安装操作: ((SPUUserUpdateChoice) -> Void)?
    private var 退出回复: NSApplication?
    private var 已收字节: UInt64 = 0
    private var 总字节: UInt64 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let 配置 = Bundle.main.infoDictionary ?? [:]
        guard let 地址 = 配置["SUFeedURL"] as? String, let URL信息 = URLComponents(string: 地址),
              URL信息.scheme == "https", URL信息.host != nil, URL信息.user == nil,
              URL信息.password == nil, URL信息.fragment == nil,
              let 公钥 = 配置["SUPublicEDKey"] as? String, Data(base64Encoded: 公钥)?.count == 32,
              配置["SURequireSignedFeed"] as? Bool == true,
              配置["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              配置["SUSignedFeedFailureExpirationInterval"] as? Int == 0 else { return }

        let 引擎 = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        do {
            try 引擎.start()
            更新器 = 引擎
            引擎.automaticallyDownloadsUpdates = false
            自动检查 = 引擎.automaticallyChecksForUpdates
            可检查 = true
        } catch {
            记录错误(error)
        }
    }

    func 设置自动检查(_ 启用: Bool) {
        guard let 更新器 else { return }
        更新器.automaticallyChecksForUpdates = 启用
        自动检查 = 更新器.automaticallyChecksForUpdates
    }

    func 执行当前操作() {
        switch 当前状态 {
        case .发现新版:
            guard let 下载操作 else { return }
            self.下载操作 = nil
            开始下载()
            下载操作(.install)
        case .待安装:
            guard let 安装操作 else { return }
            self.安装操作 = nil
            当前状态 = .安装中
            安装操作(.install)
        case .当前版本, .已是最新版, .失败:
            guard let 更新器, 更新器.canCheckForUpdates else { return }
            当前状态 = .检查中
            更新器.checkForUpdates()
        case .检查中, .下载中, .校验中, .安装中:
            break
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch 当前状态 {
        case .校验中, .待安装:
            // Sparkle 可能在退出时安装已校验的更新。普通退出先明确取消这次安装。
            退出回复 = sender
            取消待安装更新()
            return .terminateLater
        default:
            return .terminateNow
        }
    }

    private func 取消待安装更新() {
        guard let 安装操作, 退出回复 != nil else { return }
        self.安装操作 = nil
        安装操作(.skip)
    }

    private func 恢复待退出() {
        guard let 应用 = 退出回复 else { return }
        退出回复 = nil
        Task { @MainActor in 应用.reply(toApplicationShouldTerminate: true) }
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: 自动检查, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        当前状态 = .检查中
    }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if item.isInformationOnlyUpdate {
            当前状态 = .失败("此版本需要手动安装。")
            reply(.dismiss)
        } else if state.stage == .installing {
            showReady(toInstallAndRelaunch: reply)
        } else {
            下载操作 = reply
            当前状态 = .发现新版(item.displayVersionString)
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        let 原因 = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        switch 原因?.intValue {
        case Int(SPUNoUpdateFoundReason.onLatestVersion.rawValue),
             Int(SPUNoUpdateFoundReason.onNewerThanLatestVersion.rawValue):
            当前状态 = .已是最新版
        default:
            当前状态 = .失败("没有适用于当前系统的更新。")
        }
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        记录错误(error)
        acknowledgement()
        恢复待退出()
    }

    private func 记录错误(_ 错误: Error) {
        当前状态 = .失败(错误.localizedDescription)
        下载操作 = nil
        安装操作 = nil
        下载百分比 = nil
    }

    private func 开始下载() {
        当前状态 = .下载中
        下载百分比 = nil
        已收字节 = 0
        总字节 = 0
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) { 开始下载() }

    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) {
        总字节 = length
        更新下载百分比()
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        let (合计, 溢出) = 已收字节.addingReportingOverflow(length)
        已收字节 = 溢出 ? .max : 合计
        更新下载百分比()
    }

    private func 更新下载百分比() {
        guard 总字节 > 0 else { return }
        let 百分比 = Int(min(100, 100 * Double(已收字节) / Double(总字节)))
        if 下载百分比 != 百分比 { 下载百分比 = 百分比 }
    }

    func showDownloadDidStartExtractingUpdate() { 当前状态 = .校验中 }
    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        安装操作 = reply
        当前状态 = .待安装
        取消待安装更新()
    }

    func showInstallingUpdate(withApplicationTerminated terminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        当前状态 = .安装中
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        当前状态 = .当前版本
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        下载操作 = nil
        安装操作 = nil
        下载百分比 = nil
        switch 当前状态 {
        case .失败, .已是最新版: break
        default: 当前状态 = .当前版本
        }
        恢复待退出()
    }

    func showUpdateInFocus() {}
}
