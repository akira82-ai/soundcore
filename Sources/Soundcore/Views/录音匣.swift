import SoundcoreKit
import SwiftUI

struct 录音匣: View {
    private enum 范围 {
        case 全部, 未转录, 待整理, 加星
    }

    let 控制器: 录音匣控制器
    @State private var 当前范围: 范围 = .全部
    @State private var 展开 = true
    @State private var 搜索 = ""
    @State private var 选中: UInt32?
    @State private var 错误: String?

    private var 待接入: Bool { 当前范围 == .未转录 || 当前范围 == .待整理 }

    var body: some View {
        let 分组 = 待接入 ? [] : 控制器.分组(搜索: 搜索, 仅加星: 当前范围 == .加星)
        let 条目 = 分组.lazy.flatMap(\.录音).first { $0.id == 选中 }

        NavigationSplitView {
            List {
                Button {
                    if 当前范围 == .全部 { 展开.toggle() }
                    else { 当前范围 = .全部 }
                } label: {
                    HStack {
                        Label("录音匣", systemImage: "tray")
                        Spacer()
                        Text(控制器.总数, format: .number)
                        Image(systemName: 展开 ? "chevron.down" : "chevron.right")
                    }
                }
                .help(展开 ? "收起录音处理入口" : "展开录音处理入口")
                if 展开 {
                    Button("未转录") { 当前范围 = .未转录 }
                        .padding(.leading, 16)
                    Button("待整理") { 当前范围 = .待整理 }
                        .padding(.leading, 16)
                }
                Button { 当前范围 = .加星 } label: { Label("加星", systemImage: "star") }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 155, ideal: 175)
        } content: {
            List(selection: $选中) {
                ForEach(分组, id: \.日期) { 组 in
                    Section {
                        ForEach(组.录音) { 录音 in
                            VStack(alignment: .leading) {
                                Text(录音.标题)
                                Text("录音豆 · \(Duration.seconds(录音.时长).formatted(.time(pattern: .minuteSecond)))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(录音.id)
                        }
                    } header: {
                        Text(组.日期?.formatted(date: .abbreviated, time: .omitted) ?? "日期未知")
                    }
                }
            }
            .searchable(text: $搜索, placement: .automatic, prompt: "搜索录音标题")
            .overlay {
                if 分组.isEmpty {
                    ContentUnavailableView(
                        待接入 ? "处理状态尚未接入" : "没有录音", systemImage: "waveform"
                    )
                    .allowsHitTesting(false)
                }
            }
            .navigationSplitViewColumnWidth(min: 215, ideal: 260)
        } detail: {
            if let 条目 {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(条目.标题).font(.title2)
                        Spacer()
                        Button {
                            do { try 控制器.切换加星(条目) }
                            catch { self.错误 = String(describing: error) }
                        } label: {
                            Label(条目.已加星 == true ? "取消加星" : "加星",
                                  systemImage: 条目.已加星 == true ? "star.fill" : "star")
                        }
                    }
                    Text(条目.录制时间?.formatted() ?? "日期未知")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding()
            } else {
                ContentUnavailableView("选择一条录音", systemImage: "waveform")
            }
        }
        .alert("加星状态保存失败", isPresented: Binding(
            get: { 错误 != nil },
            set: { if !$0 { 错误 = nil } }
        )) {
            Button("好", role: .cancel) { 错误 = nil }
        } message: {
            Text(错误 ?? "")
        }
    }
}
