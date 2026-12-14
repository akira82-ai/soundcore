import Foundation
import Testing
@testable import SoundcoreKit

@MainActor private final class 主线程上的状态 {
    var 表: [Int] = []
}

/// 控制器在主线程上调设备的异步接口，交进去的闭包要改主线程上的状态。
/// 记接口调用 得跟着调用方的隔离域跑，不然这里过不了 Swift 6 的数据竞争检查，或者闭包跑到了别的线程上。
@Test @MainActor func 从主线程上调异步的接口调用，闭包里能改主线程的状态() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 日志 = 房.日志器.取名("设备控制器")
    let 状态 = 主线程上的状态()

    let 结果 = await 日志.记接口调用("设备信息") { [状态, 房] in
        // 挂起来一下，回来还在主线程上
        await Task.yield()
        状态.表.append(1)
        状态.表.append(2)
        房.时钟.走(0.4)
        return "回包"
    }

    #expect(结果 == "回包")
    #expect(状态.表 == [1, 2])
    let 行 = 拆行(try 房.读())
    #expect(行.last?.hasSuffix("[常规] [设备控制器] 设备信息 成功，耗时 400 毫秒") == true)
}
