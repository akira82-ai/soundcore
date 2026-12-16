import Foundation

public enum 文本接口设置 {
    private static let 服务 = "Soundcore.Text.Completions"

    struct 配置: Codable {
        let 端点: URL
        let 模型: String
        let 密钥: String
    }

    static func 读取() throws -> 配置? {
        guard let 数据 = try 转录密钥.读取数据(服务: 服务) else { return nil }
        return try JSONDecoder().decode(配置.self, from: 数据)
    }

    public static func 当前自定义配置() throws -> (地址: String, 模型: String)? {
        guard let 配置 = try 读取() else { return nil }
        return (配置.端点.absoluteString, 配置.模型)
    }

    public static func 保存(地址: String, 模型: String, 密钥: String) throws {
        let 输入 = 地址.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let 地址组件 = URLComponents(string: 输入),
              地址组件.scheme?.lowercased() == "https", let 主机 = 地址组件.host, !主机.isEmpty,
              地址组件.user == nil, 地址组件.password == nil,
              地址组件.query == nil, 地址组件.fragment == nil, let 地址 = 地址组件.url else {
            throw 整理错误("请输入不含凭据、查询参数或片段的 HTTPS 接口地址")
        }
        let 模型 = 模型.trimmingCharacters(in: .whitespacesAndNewlines)
        let 密钥 = 密钥.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !模型.isEmpty, !密钥.isEmpty, 密钥.rangeOfCharacter(from: .newlines) == nil else {
            throw 整理错误("请填写模型名称和有效的 API 密钥")
        }
        let 路径 = 地址.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let 端点 = 路径 == "chat/completions" || 路径.hasSuffix("/chat/completions")
            ? 地址 : 地址.appendingPathComponent("chat").appendingPathComponent("completions")
        let 数据 = try JSONEncoder().encode(配置(端点: 端点, 模型: 模型, 密钥: 密钥))
        try 转录密钥.保存数据(数据, 服务: 服务)
    }

    public static func 恢复DeepSeek() throws {
        try 转录密钥.删除(服务: 服务)
    }
}
