import Foundation
import Security

enum 转录密钥 {
    private static var 查询: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Soundcore.DeepSeek.ASR",
            kSecAttrAccount as String: "api-key"
        ]
    }

    static var 环境密钥: String? {
        guard let 值 = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !值.isEmpty else { return nil }
        return 值
    }

    static func 读取可用密钥() throws -> String? {
        try 读取() ?? 环境密钥
    }

    static func 已保存() throws -> Bool {
        let 状态 = SecItemCopyMatching(查询 as CFDictionary, nil)
        if 状态 == errSecItemNotFound { return false }
        try 检查(状态)
        return true
    }

    static func 读取() throws -> String? {
        var 条件 = 查询
        条件[kSecReturnData as String] = true
        var 内容: CFTypeRef?
        let 状态 = SecItemCopyMatching(条件 as CFDictionary, &内容)
        if 状态 == errSecItemNotFound { return nil }
        try 检查(状态)
        guard let 数据 = 内容 as? Data, let 密钥 = String(data: 数据, encoding: .utf8) else {
            throw 密钥错误(说明: "钥匙串里的转录密钥格式无效")
        }
        return 密钥
    }

    static func 保存(_ 密钥: String) throws {
        let 新值 = [kSecValueData as String: Data(密钥.utf8)]
        let 状态 = SecItemUpdate(查询 as CFDictionary, 新值 as CFDictionary)
        if 状态 == errSecItemNotFound {
            let 新项目 = 查询.merging(新值) { _, 新 in 新 }
            let 添加状态 = SecItemAdd(新项目 as CFDictionary, nil)
            if 添加状态 == errSecDuplicateItem {
                try 检查(SecItemUpdate(查询 as CFDictionary, 新值 as CFDictionary))
            } else {
                try 检查(添加状态)
            }
        } else {
            try 检查(状态)
        }
    }

    private static func 检查(_ 状态: OSStatus) throws {
        guard 状态 == errSecSuccess else {
            let 原因 = SecCopyErrorMessageString(状态, nil) as String? ?? "错误代码 \(状态)"
            throw 密钥错误(说明: "无法访问 macOS 钥匙串：\(原因)")
        }
    }
}

private struct 密钥错误: LocalizedError {
    let 说明: String
    var errorDescription: String? { 说明 }
}
