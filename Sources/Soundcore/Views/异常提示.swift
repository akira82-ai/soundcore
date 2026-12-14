import SwiftUI

enum 异常样式 {
    static let 文字 = Color(red: 133 / 255, green: 53 / 255, blue: 62 / 255)
    static let 底色 = Color(red: 1, green: 241 / 255, blue: 242 / 255)
    static let 边线 = Color(red: 242 / 255, green: 210 / 255, blue: 213 / 255)
}

struct 异常提示<操作: View>: View {
    let 消息: String
    let 操作区: 操作

    init(_ 消息: String, @ViewBuilder 操作区: () -> 操作) {
        self.消息 = 消息
        self.操作区 = 操作区()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(消息)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            操作区
        }
        .font(.footnote)
        .foregroundStyle(异常样式.文字)
        .tint(异常样式.文字)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(异常样式.底色, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(异常样式.边线).allowsHitTesting(false) }
    }
}

extension 异常提示 where 操作 == EmptyView {
    init(_ 消息: String) { self.init(消息) { EmptyView() } }
}
