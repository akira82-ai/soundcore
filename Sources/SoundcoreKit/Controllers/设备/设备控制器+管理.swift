import Foundation

public struct 录音豆记录: Identifiable, Codable, Equatable {
    public let id: String
    public internal(set) var 蓝牙标识: UUID
    public internal(set) var 名称: String
    public internal(set) var 备注 = ""
    public var 显示名: String { 备注.isEmpty ? 名称 : 备注 }
    public var 识别码: String { 找到的设备.识别码(MAC: nil, id: id) ?? "" }

    public static let 备注中文字上限 = 7

    public static func 限制备注(_ 备注: String) -> String {
        var 剩余 = 备注中文字上限 * 2
        return String(备注.prefix { 字 in
            剩余 -= 字.asciiValue.map { (32...126).contains($0) } == true ? 1 : 2
            return 剩余 >= 0
        })
    }

    init(_ 设备: 找到的设备) {
        id = 设备.管理标识
        蓝牙标识 = 设备.id
        名称 = 设备.名字
    }
}

public extension 找到的设备 {
    var 管理标识: String { MAC ?? id.uuidString }
}

extension 设备控制器 {
    private var 历史键: String { "Soundcore.录音豆历史" }
    private var 旧台账设备键: String { "Soundcore.旧台账录音豆" }

    func 载入历史设备() throws {
        guard let 管理偏好 else { return }
        if let 数据 = 管理偏好.data(forKey: 历史键) {
            历史设备 = try JSONDecoder().decode([录音豆记录].self, from: 数据)
        } else if let 旧设备 = 蓝牙.记住的设备 {
            历史设备 = [录音豆记录(旧设备)]
            管理偏好.set(旧设备.管理标识, forKey: 旧台账设备键)
            try 保存历史()
        }
    }

    private func 保存历史() throws {
        guard let 管理偏好 else { return }
        管理偏好.set(try JSONEncoder().encode(历史设备), forKey: 历史键)
    }

    private func 保存管理变更() {
        do { try 保存历史() }
        catch {
            管理提示 = "保存设备记录失败"
            日志.错误("保存设备记录失败：\(error)")
        }
    }

    func 记录已连接设备() {
        guard let 设备 = 蓝牙.当前设备 else { return }
        if let 索引 = 历史设备.firstIndex(where: { $0.id == 设备.管理标识 || $0.蓝牙标识 == 设备.id }) {
            历史设备[索引].蓝牙标识 = 设备.id
            历史设备[索引].名称 = 设备.名字
            当前设备标识 = 历史设备[索引].id
        } else {
            let 记录 = 录音豆记录(设备)
            let 前方候选 = 管理候选.prefix { $0.id != 设备.id }
            let 插入位置 = 管理会话打开 && 管理候选.contains(where: { $0.id == 设备.id })
                ? 前方候选.filter { 候选 in
                    历史设备.contains { 管理会话新连接.contains($0.id) && 匹配($0, 候选) }
                }.count : 0
            历史设备.insert(记录, at: 插入位置)
            if 管理会话打开 { 管理会话新连接.insert(记录.id) }
            当前设备标识 = 记录.id
        }
        if 正在切换设备 != nil { 结束管理切换("") }
        保存管理变更()
        if let 当前设备标识 {
            管理连接错误[当前设备标识] = nil
            载入当前设备台账(当前设备标识)
        }
    }

    private func 载入当前设备台账(_ 标识: String) {
        guard let 管理偏好 else { return }
        if 管理偏好.string(forKey: 旧台账设备键) == nil {
            管理偏好.set(标识, forKey: 旧台账设备键)
        }
        let 文件 = 管理偏好.string(forKey: 旧台账设备键) == 标识 ? 台账文件 :
            台账文件.deletingPathExtension().appendingPathExtension(标识.replacingOccurrences(of: ":", with: "-") + ".json")
        guard 文件 != 当前台账文件 else { return }
        当前台账文件 = 文件
        do {
            台账 = try 设备台账(文件: 文件)
            当前台账可保存 = true
        } catch {
            台账 = 设备台账()
            当前台账可保存 = false
            最近的问题 = .台账存不进去(原因: String(describing: error))
            日志.错误(String(describing: error))
        }
    }

    @discardableResult
    public func 打开设备管理() -> Bool {
        guard !管理会话打开 else { return false }
        管理会话打开 = true
        管理提示 = ""
        管理连接错误 = [:]
        管理候选 = 发现的设备
        if 连接状态 == .正在连接, 在等上次的设备 {
            管理回连中 = true
            开始等上次的设备()
        } else if 连接状态 == .没连接, 蓝牙.有记住的设备, 自动连接允许 {
            蓝牙.回连()
        }
        return true
    }

    public func 关闭设备管理() {
        guard 管理会话打开 else { return }
        管理会话打开 = false
        if 正在管理扫描 { 结束管理扫描("") }
        if 正在切换设备 != nil {
            结束管理切换("")
            蓝牙.断开(忘记设备: false)
        }
        管理回连中 = false
        管理候选 = []
        管理会话新连接 = []
        if 连接状态 == .没连接 { 稍后再连() }
    }

    public func 管理扫描() {
        guard 管理会话打开, !正在管理扫描, 正在切换设备 == nil else { return }
        if 管理回连中 {
            管理回连中 = false
            蓝牙.断开(忘记设备: false)
        }
        switch 连接状态 {
        case .蓝牙没开, .没有蓝牙权限:
            管理提示 = 连接状态.描述
            return
        case .正在连接:
            管理提示 = "正在连接录音豆，请稍候"
            return
        case .没连接, .正在扫描, .已连上:
            break
        }
        正在管理扫描 = true
        本批发现设备 = false
        管理提示 = ""
        let 原有数量 = 新发现设备.count
        蓝牙.开始扫描()
        管理扫描计时 = Task { [weak self] in
            await self?.等待(4)
            guard let self, !Task.isCancelled else { return }
            let 数量 = max(0, 新发现设备.count - 原有数量)
            if 数量 > 0 {
                结束管理扫描("发现 \(数量) 台新设备")
            } else if 本批发现设备 {
                结束管理扫描("没有新的录音豆")
            } else {
                结束管理扫描("没扫到录音豆。请从充电仓取出后再扫描。")
            }
        }
    }

    func 更新管理候选(_ 新结果: [找到的设备]) {
        if !新结果.isEmpty { 本批发现设备 = true }
        var 新增: [找到的设备] = []
        for 设备 in 新结果 {
            if let 索引 = 管理候选.firstIndex(where: { $0.管理标识 == 设备.管理标识 || $0.id == 设备.id }) {
                if 设备.MAC != nil || 管理候选[索引].MAC == nil { 管理候选[索引] = 设备 }
            } else if !新增.contains(where: { $0.管理标识 == 设备.管理标识 || $0.id == 设备.id }) {
                新增.append(设备)
            }
        }
        // 本次扫描已加入的设备保留发现顺序，下一批排在旧条目前。
        管理候选.insert(contentsOf: 新增, at: 本批已加入数量)
        本批已加入数量 += 新增.count
    }

    func 结束管理扫描(_ 提示: String) {
        管理扫描计时?.cancel()
        管理扫描计时 = nil
        正在管理扫描 = false
        本批已加入数量 = 0
        蓝牙.停止扫描()
        管理提示 = 提示
    }

    public var 新发现设备: [找到的设备] {
        管理候选.filter { 候选 in !历史设备.contains { 匹配($0, 候选) } }
    }

    private func 匹配(_ 历史: 录音豆记录, _ 候选: 找到的设备) -> Bool {
        历史.id == 候选.管理标识 || 历史.蓝牙标识 == 候选.id
    }

    public func 附近设备(_ 历史: 录音豆记录) -> 找到的设备? {
        管理候选.first { 匹配(历史, $0) }
    }

    public func 保存备注(_ 备注: String, 设备 标识: String) {
        guard let 索引 = 历史设备.firstIndex(where: { $0.id == 标识 }) else { return }
        let 文字 = 备注.trimmingCharacters(in: .whitespacesAndNewlines)
        guard 文字 != 历史设备[索引].备注 else { return }
        历史设备[索引].备注 = 录音豆记录.限制备注(文字)
        保存管理变更()
    }

    public func 切换设备(_ 历史: 录音豆记录) {
        guard 当前设备标识 != 历史.id, let 目标 = 附近设备(历史) else { return }
        管理连接(目标, 行标识: 历史.id)
    }

    public func 连接新设备(_ 候选: 找到的设备) {
        guard let 目标 = 新发现设备.first(where: { $0.id == 候选.id }) else { return }
        管理连接(目标, 行标识: 目标.管理标识)
    }

    private func 管理连接(_ 目标: 找到的设备, 行标识: String) {
        guard 管理会话打开, !切换受限, !正在管理扫描, 正在切换设备 == nil,
              连接状态 == .已连上 || 连接状态 == .没连接 else { return }
        正在切换设备 = 行标识
        管理连接目标 = 目标.id
        管理连接错误[行标识] = nil
        管理提示 = ""
        自动连接允许 = false
        if 连接状态 == .已连上 { 蓝牙.断开(忘记设备: false) }
        蓝牙.连接(目标.id)
        切换计时 = Task { [weak self] in
            await self?.等待(30)
            guard let self, !Task.isCancelled, 管理连接目标 == 目标.id else { return }
            结束管理切换("连接超时")
            蓝牙.断开(忘记设备: false)
        }
    }

    func 结束管理切换(_ 提示: String) {
        切换计时?.cancel()
        切换计时 = nil
        if let 行标识 = 正在切换设备, !提示.isEmpty { 管理连接错误[行标识] = 提示 }
        正在切换设备 = nil
        管理连接目标 = nil
        自动连接允许 = 提示.isEmpty
    }

    public func 管理候选的已连接记录(_ 候选: 找到的设备) -> 录音豆记录? {
        历史设备.first { 管理会话新连接.contains($0.id) && 匹配($0, 候选) }
    }

    public var 管理原有历史: [录音豆记录] {
        历史设备.filter { !管理会话新连接.contains($0.id) }
    }

    public func 移除设备(_ 历史: 录音豆记录) {
        guard 正在切换设备 == nil, 历史.id != 当前设备标识 || !切换受限 else { return }
        let 记住这台 = 蓝牙.记住的设备.map { 匹配(历史, $0) } ?? false
        if 历史.id == 当前设备标识 {
            断开()
        }
        if 记住这台 { 蓝牙.清除回连目标() }
        本批已加入数量 -= 管理候选.prefix(本批已加入数量).filter { 匹配(历史, $0) }.count
        管理候选.removeAll { 匹配(历史, $0) }
        发现的设备.removeAll { 匹配(历史, $0) }
        历史设备.removeAll { $0.id == 历史.id }
        管理会话新连接.remove(历史.id)
        管理连接错误[历史.id] = nil
        保存管理变更()
    }
}
