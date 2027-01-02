import Foundation

package enum 全局搜索 {
    package enum 位置: Equatable, Sendable {
        case 最近录音, 标题, 标签(整理控制器.标签类型, 名称: String), 摘要, 关键事项(UUID), 文字稿(Int64)
    }

    package struct 命中: Equatable, Sendable {
        package let 编号: UInt32
        package let 标题: String
        package let 片段: String
        package let 位置: 全局搜索.位置
        package var 秒数: TimeInterval? = nil

        package var 页面: 整理控制器.标签类型? {
            switch 位置 {
            case .标签(let 类型, _): 类型
            case .摘要: .摘要
            case .关键事项: .待办
            default: nil
            }
        }

        package var 帧: Int64? {
            if case .文字稿(let 帧) = 位置 { return 帧 }
            return nil
        }

        package var 事项: UUID? {
            if case .关键事项(let 编号) = 位置 { return 编号 }
            return nil
        }
    }

    package struct 资料: Sendable {
        package let 编号: UInt32
        package let 标题: String
        package let 标签: [(类型: 整理控制器.标签类型, 名称: String)]
        package let 摘要: String?
        package let 事项: [(id: UUID, 正文: String)]
        package let 文字稿: 转录控制器.文字稿?

        package init(编号: UInt32, 标题: String, 标签: [(整理控制器.标签类型, String)], 摘要: String?,
                     事项: [(UUID, String)], 文字稿: 转录控制器.文字稿?) {
            self.编号 = 编号
            self.标题 = 标题
            self.标签 = 标签
            self.摘要 = 摘要
            self.事项 = 事项
            self.文字稿 = 文字稿
        }
    }

    package static func 查找(_ 资料: [资料], 关键词: String) -> [命中] {
        var 匹配: [命中] = []
        let 上限 = 20
        for 录音 in 资料 {
            guard !Task.isCancelled, 匹配.count < 上限 else { break }
            func 添加(_ 位置: 位置, _ 片段: String, 秒数: TimeInterval? = nil) {
                匹配.append(命中(编号: 录音.编号, 标题: 录音.标题, 片段: 片段, 位置: 位置, 秒数: 秒数))
            }
            if 关键词.isEmpty {
                添加(.最近录音, "录音")
                continue
            }
            if 录音.标题.localizedStandardContains(关键词) { 添加(.标题, 录音.标题) }
            for 标签 in 录音.标签 {
                guard 匹配.count < 上限 else { break }
                if 标签.名称.localizedStandardContains(关键词) {
                    添加(.标签(标签.类型, 名称: 标签.名称), 标签.名称)
                }
            }
            if 匹配.count < 上限, let 摘要 = 录音.摘要, 摘要.localizedStandardContains(关键词) {
                添加(.摘要, 摘取(摘要, 关键词))
            }
            for 事项 in 录音.事项 {
                guard !Task.isCancelled, 匹配.count < 上限 else { break }
                if 事项.正文.localizedStandardContains(关键词) {
                    添加(.关键事项(事项.id), 摘取(事项.正文, 关键词))
                }
            }
            if let 文字稿 = 录音.文字稿 {
                for 段落 in 文字稿.段落列表 {
                    guard !Task.isCancelled, 匹配.count < 上限 else { break }
                    if let 文字 = 段落.文字, 文字.localizedStandardContains(关键词) {
                        let 秒 = Double(段落.开始帧) / 文字稿.采样率
                        添加(.文字稿(段落.开始帧), 摘取(文字, 关键词),
                           秒数: 秒.isFinite && 秒 >= 0 && 秒 < Double(Int.max) ? 秒 : nil)
                    }
                }
            }
        }
        return 匹配
    }

    private static func 摘取(_ 内容: String, _ 关键词: String) -> String {
        let 文字 = 内容.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let 命中 = 文字.localizedStandardRange(of: 关键词)?.lowerBound ?? 文字.startIndex
        let 开始 = 文字.index(命中, offsetBy: -12, limitedBy: 文字.startIndex) ?? 文字.startIndex
        let 结束 = 文字.index(开始, offsetBy: 100, limitedBy: 文字.endIndex) ?? 文字.endIndex
        return (开始 == 文字.startIndex ? "" : "…") + 文字[开始..<结束] + (结束 == 文字.endIndex ? "" : "…")
    }
}
