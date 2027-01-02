import SoundcoreKit
import SwiftUI

/// 录音豆里的录音、下载进度、不见了和出了问题的事实。验收第 4、5、7 条。
struct 设备清单块: View {
    let 设备: 设备控制器
    let 要删除: (UInt32) -> Void

    var body: some View {
        GroupBox("录音豆里的录音") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("刷新清单", systemImage: "arrow.clockwise") { 设备.刷新清单() }
                        .labelStyle(.titleOnly)
                        .disabled(设备.连接状态 != .已连上 || 设备.正在列清单)
                    if 设备.正在列清单 { Text("正在列清单") }
                }
                if let 进度 = 设备.下载中 {
                    ProgressView(value: 进度.比例) {
                        Text("正在下载 \(进度.编号)")
                    } currentValueLabel: {
                        Text("\(进度.已收) / \(进度.预期) 字节")
                    }
                }
                if !设备.下载队列.isEmpty { Text("还排着 \(设备.下载队列.count) 条") }

                ForEach(设备.设备清单) { 条 in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(条.开始时间.map { $0.formatted(date: .numeric, time: .standard) } ?? "编号 \(条.id)")
                            Text(String(format: "%.1f 秒", 条.时长))
                        }
                        Spacer()
                        Text(条.没结束 ? "没结束" : (条.已下载 ? "已下载" : "本机还没有"))
                        Button("下载") { 设备.下载(条.id) }
                            .disabled(!设备.可以下载(条.id))
                        Button("从录音豆删除", role: .destructive) { 要删除(条.id) }
                            .disabled(!设备.可以删除(条.id))
                    }
                }

                if !设备.不见的录音.isEmpty {
                    异常提示("上次在录音豆里、这次不在了的录音 \(设备.不见的录音.count) 条，其中 \(设备.不见的里没下载过的) 条本机没下载过："
                         + 设备.不见的录音.map(String.init).joined(separator: "、"))
                }
                if let 问题 = 设备.最近的问题 {
                    异常提示("最近的问题：" + 问题.description)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
