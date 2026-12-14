/// 带来源的日志入口，由 日志器.取名 拿到。模型层和控制器层都拿它写，各层用各的来源。
public struct 日志入口: Sendable {
    public let 来源: String
    let 日志器: 日志器

    init(来源: String, 日志器: 日志器) {
        self.来源 = 来源
        self.日志器 = 日志器
    }

    public func 错误(_ 内容: String) { 日志器.记(.错误, 来源: 来源, 内容: 内容) }
    public func 常规(_ 内容: String) { 日志器.记(.常规, 来源: 来源, 内容: 内容) }
    public func 调试(_ 内容: String) { 日志器.记(.调试, 来源: 来源, 内容: 内容) }

    /// 作者做了一件事，记成「用户：××」。
    public func 用户(_ 操作: String) { 常规("用户：\(操作)") }

    /// 记一次外部接口调用：调了什么、耗时多久、结果如何。
    /// 开头记一行调试，成功记一行常规，失败记一行错误后把错误原样抛出。耗时按日志器的时钟算。
    @discardableResult
    public func 记接口调用<T>(_ 名称: String, _ 调用: () throws -> T) rethrows -> T {
        调试("调用 \(名称)")
        let 开始 = 日志器.现在
        do {
            let 结果 = try 调用()
            常规("\(名称) 成功，耗时 \(日志器.耗时毫秒(自: 开始)) 毫秒")
            return 结果
        } catch {
            错误("\(名称) 失败：\(error)，耗时 \(日志器.耗时毫秒(自: 开始)) 毫秒")
            throw error
        }
    }

    /// 异步版，给要 await 的接口用。
    /// 跟着调用方的隔离域跑：从主 actor 上调时，这一段和闭包都在主 actor 上执行。
    /// 不这样做的话，主 actor 上的调用方交进来的闭包是非 Sendable 的，交给非隔离的异步函数会被判成数据竞争。
    @discardableResult
    public func 记接口调用<T>(_ 名称: String, isolation: isolated (any Actor)? = #isolation,
                               _ 调用: () async throws -> T) async rethrows -> T {
        调试("调用 \(名称)")
        let 开始 = 日志器.现在
        do {
            let 结果 = try await 调用()
            常规("\(名称) 成功，耗时 \(日志器.耗时毫秒(自: 开始)) 毫秒")
            return 结果
        } catch {
            错误("\(名称) 失败：\(error)，耗时 \(日志器.耗时毫秒(自: 开始)) 毫秒")
            throw error
        }
    }
}
