import Foundation
import Testing
@testable import SoundcoreKit

@Test func 行格式是时间级别来源内容() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14, 3, 4))
    defer { 房.用完就删() }
    房.日志器.取名("蓝牙").常规("已建立连接，查找服务")
    let 内容 = try 房.读()
    #expect(内容.hasSuffix("2026-12-09 14:03:04 [常规] [蓝牙] 已建立连接，查找服务\n"))
}

@Test func 三级都落盘() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9))
    defer { 房.用完就删() }
    let 日志 = 房.日志器.取名("设备控制器")
    日志.错误("连接失败")
    日志.常规("通道就绪")
    日志.调试("→ 08 EE")
    let 行 = 拆行(try 房.读())
    #expect(行.count == 4)   // 第一行是日志器自己的清理记录
    #expect(行[0].hasSuffix("[调试] [日志] 清理旧日志：没有要清的"))
    #expect(行[1].hasSuffix("[错误] [设备控制器] 连接失败"))
    #expect(行[2].hasSuffix("[常规] [设备控制器] 通道就绪"))
    #expect(行[3].hasSuffix("[调试] [设备控制器] → 08 EE"))
}

@Test func 作者的操作记成用户开头() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 8, 30))
    defer { 房.用完就删() }
    房.日志器.取名("App").用户("打开 App")
    #expect(拆行(try 房.读()).last == "2026-12-09 08:30:00 [常规] [App] 用户：打开 App")
}

@Test func 内容里的换行压成一行() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9))
    defer { 房.用完就删() }
    房.日志器.取名("蓝牙").错误("第一行\n第二行\r\n第三行")
    let 行 = 拆行(try 房.读())
    #expect(行.count == 2)
    #expect(行[1].hasSuffix("第一行\\n第二行\\n第三行"))
}

// 上一轮的 bug：同一天再启动，建文件的调用把当天已有的日志清空了。
@Test func 同一天第二次启动不清空当天的日志() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 11, 2))
    defer { 房.用完就删() }
    房.日志器.取名("App").用户("打开 App")
    房.日志器.取名("蓝牙").常规("第一轮的连接记录")
    let 第一轮 = try 房.读()

    // 同一天过一会儿再启动：新的日志器，同一个目录。
    房.时钟.拨到(这一天(2026, 12, 9, 11, 10))
    let 第二轮 = 日志器(时钟: { 房.时钟.现在 }, 日历: 测试日历)
    try 第二轮.配置(目录: 房.目录)
    第二轮.取名("App").用户("打开 App")
    let 全部 = try 房.读()

    #expect(全部.hasPrefix(第一轮))
    let 行 = 拆行(全部)
    #expect(行.count == 5)
    #expect(行[2].hasSuffix("第一轮的连接记录"))
    #expect(行[4] == "2026-12-09 11:10:00 [常规] [App] 用户：打开 App")
}

@Test func 启动时清掉前天和更早的日志() async throws {
    let 现在 = 这一天(2026, 12, 9, 14)
    let 房 = try 日志临时目录(现在: 现在, 先放: [
        // 前天的文件，修改时间很新（比如被备份软件碰过）也清
        ("Soundcore-2026-12-07.log", 现在),
        ("Soundcore-2026-12-08.log", 现在 - 3 * 3600),
        ("Soundcore-2026-12-09.log", 现在 - 3600),
    ])
    defer { 房.用完就删() }
    #expect(!房.还在("Soundcore-2026-12-07.log"))
    #expect(房.还在("Soundcore-2026-12-08.log"))
    #expect(房.还在("Soundcore-2026-12-09.log"))
    // 今天原来就有的文件是接着写，不是重建
    let 内容 = try 房.读()
    #expect(内容.hasPrefix("旧日志\n"))
    #expect(内容.contains("清理旧日志：清掉 Soundcore-2026-12-07.log"))
}

@Test func 修改时间超过二十四小时的昨天的也清() async throws {
    let 现在 = 这一天(2026, 12, 9, 14)
    let 房 = try 日志临时目录(现在: 现在, 先放: [("Soundcore-2026-12-08.log", 现在 - 24 * 3600 - 60)])
    defer { 房.用完就删() }
    #expect(!房.还在("Soundcore-2026-12-08.log"))
}

@Test func 昨天的日志修改时间在二十四小时内就留着() async throws {
    let 现在 = 这一天(2026, 12, 9, 14)
    let 房 = try 日志临时目录(现在: 现在, 先放: [("Soundcore-2026-12-08.log", 现在 - 24 * 3600 + 60)])
    defer { 房.用完就删() }
    #expect(房.还在("Soundcore-2026-12-08.log"))
}

// 时钟往回拨过零点，会回头写前一天的文件。刚写的那个不能删，那是最新的一段日志。
@Test func 时钟往回拨过零点不删刚写的日志() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 0, 0, 5))
    defer { 房.用完就删() }
    let 日志 = 房.日志器.取名("蓝牙")
    日志.调试("零点以后写的")

    房.时钟.拨到(这一天(2026, 12, 8, 23, 59, 50))
    日志.调试("往回拨以后写的")

    #expect(房.还在("Soundcore-2026-12-09.log"))
    let 九号 = try 房.读("Soundcore-2026-12-09.log")
    let 八号 = try 房.读("Soundcore-2026-12-08.log")
    #expect(九号.contains("零点以后写的") && !九号.contains("往回拨以后写的"))
    #expect(八号.contains("往回拨以后写的") && !八号.contains("零点以后写的"))
}

// 时钟拨错过的话，会留下名字上的日期在今天之后的文件。它只按修改时间清，放够 24 小时就清掉。
@Test func 名字上的日期在未来的放够二十四小时就清() async throws {
    let 现在 = 这一天(2026, 12, 9, 14)
    let 房 = try 日志临时目录(现在: 现在, 先放: [("Soundcore-2026-12-20.log", 现在 - 24 * 3600 - 60)])
    defer { 房.用完就删() }
    #expect(!房.还在("Soundcore-2026-12-20.log"))
}

@Test func 无日期的旧文件清掉别的文件不动() async throws {
    let 现在 = 这一天(2026, 12, 9, 14)
    let 房 = try 日志临时目录(现在: 现在, 先放: [
        ("Soundcore.log", 现在),
        ("别的.log", 现在),
        ("Soundcore-2026-13-45.log", 现在),     // 日期不合法，不认
        ("Soundcore-2026-02-30.log", 现在),
        ("Soundcore-2026-12-07.log.1", 现在),
        ("Soundcore-日志.txt", 现在),
    ])
    defer { 房.用完就删() }
    let 剩下的 = Set(try FileManager.default.contentsOfDirectory(atPath: 房.目录.path))
    #expect(剩下的 == ["别的.log", "Soundcore-2026-13-45.log", "Soundcore-2026-02-30.log",
                     "Soundcore-2026-12-07.log.1", "Soundcore-日志.txt", "Soundcore-2026-12-09.log"])
}

// 删目录会连里面的东西一起删，所以只清普通文件。
@Test func 名字像日志的目录不删() async throws {
    let 现在 = 这一天(2026, 12, 9, 14)
    let 房 = try 日志临时目录(现在: 现在, 先放: [("Soundcore.log", 现在)])
    defer { 房.用完就删() }
    let 假日志目录 = 房.文件("Soundcore-2026-12-07.log")
    try FileManager.default.createDirectory(at: 假日志目录, withIntermediateDirectories: true)
    try Data("别删我\n".utf8).write(to: 假日志目录.appendingPathComponent("里面的文件.txt"))

    try 房.日志器.配置(目录: 房.目录)   // 同一天再启动一次，再清一遍

    let 里面的 = try String(contentsOf: 假日志目录.appendingPathComponent("里面的文件.txt"), encoding: .utf8)
    #expect(里面的 == "别删我\n")
    // 同名的旧文件照清
    #expect(!房.还在("Soundcore.log"))
}

@Test func 跨天换文件并清掉前天的日志() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 8, 23, 59, 59),
                            先放: [("Soundcore-2026-12-07.log", 这一天(2026, 12, 8, 23))])
    defer { 房.用完就删() }
    // 12-08 启动时，12-07 算昨天，修改时间也新，留着
    #expect(房.还在("Soundcore-2026-12-07.log"))
    let 日志 = 房.日志器.取名("蓝牙")
    日志.调试("跨天前")

    房.时钟.拨到(这一天(2026, 12, 9, 0, 0, 1))
    日志.调试("跨天后")

    let 昨天的 = 拆行(try 房.读("Soundcore-2026-12-08.log"))
    let 今天的 = 拆行(try 房.读("Soundcore-2026-12-09.log"))
    #expect(昨天的.last == "2026-12-08 23:59:59 [调试] [蓝牙] 跨天前")
    #expect(今天的.first == "2026-12-09 00:00:01 [调试] [蓝牙] 跨天后")
    // 到了 12-09，12-07 成了前天，跨天时清掉
    #expect(!房.还在("Soundcore-2026-12-07.log"))
    #expect(今天的.last == "2026-12-09 00:00:01 [调试] [日志] 清理旧日志：清掉 Soundcore-2026-12-07.log")
}

@Test func 目录建不出来时配置抛错() {
    let 器 = 日志器()
    // /dev/null 下面建不了目录
    #expect(throws: (any Error).self) {
        try 器.配置(目录: URL(fileURLWithPath: "/dev/null/建不出来的目录", isDirectory: true))
    }
}

@Test func 接口调用记下调了什么耗时多久和结果() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 日志 = 房.日志器.取名("蓝牙")
    let 结果 = 日志.记接口调用("设备信息") {
        房.时钟.走(0.651)
        return "设备信息回包"
    }
    #expect(结果 == "设备信息回包")
    let 行 = 拆行(try 房.读())
    #expect(行.count == 3)
    #expect(行[1].hasSuffix("[调试] [蓝牙] 调用 设备信息"))
    #expect(行[2].hasSuffix("[常规] [蓝牙] 设备信息 成功，耗时 651 毫秒"))
}

@Test func 接口调用失败记一行错误再照常抛出() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 日志 = 房.日志器.取名("蓝牙")
    #expect(throws: 测试错误.self) {
        try 日志.记接口调用("密钥协商") {
            房.时钟.走(3)
            throw 测试错误(description: "超时")
        }
    }
    let 行 = 拆行(try 房.读())
    #expect(行.count == 3)
    #expect(行[2].hasSuffix("[错误] [蓝牙] 密钥协商 失败：超时，耗时 3000 毫秒"))
}

@Test func 异步的接口调用也记() async throws {
    let 房 = try 日志临时目录(现在: 这一天(2026, 12, 9, 14))
    defer { 房.用完就删() }
    let 日志 = 房.日志器.取名("蓝牙")
    let 结果 = await 日志.记接口调用("大模型接口") { () async in
        房.时钟.走(1.5)
        return 42
    }
    #expect(结果 == 42)
    let 行 = 拆行(try 房.读())
    #expect(行.count == 3)
    #expect(行[2].hasSuffix("[常规] [蓝牙] 大模型接口 成功，耗时 1500 毫秒"))
}
