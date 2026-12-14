import Foundation
import Testing
@testable import SoundcoreKit

private func 临时台账文件() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("台账测试-\(UUID().uuidString).json")
}

@Test func 台账存了再读回来() throws {
    let 文件 = 临时台账文件()
    defer { do { try FileManager.default.removeItem(at: 文件) } catch { Issue.record("临时文件删不掉：\(error)") } }
    var 台账 = 设备台账()
    台账.上次设备上的 = [1_794_449_364, 1_794_449_500, 1_794_449_200]
    台账.本机删过的 = [1_794_449_500]
    try 台账.存(到: 文件)
    try #expect(设备台账(文件: 文件) == 台账)
}

@Test func 台账文件不在就是空的() throws {
    try #expect(设备台账(文件: 临时台账文件()) == 设备台账())
}

@Test func 台账读不懂就抛出来() throws {
    let 文件 = 临时台账文件()
    defer { do { try FileManager.default.removeItem(at: 文件) } catch { Issue.record("临时文件删不掉：\(error)") } }
    try Data("这不是台账".utf8).write(to: 文件)
    do {
        _ = try 设备台账(文件: 文件)
        Issue.record("台账读不懂却没抛出来")
    } catch let 错 as 台账错误 {
        #expect(错.说明.contains("读不了设备台账"))
    }
}

@Test func 台账写不进去就抛出来() throws {
    // 放在一个不存在的目录里，写不进去
    let 文件 = 临时台账文件().deletingPathExtension().appendingPathComponent("台账.json")
    do {
        try 设备台账().存(到: 文件)
        Issue.record("台账写不进去却没抛出来")
    } catch let 错 as 台账错误 {
        #expect(错.说明.contains("写不了设备台账"))
    }
}
