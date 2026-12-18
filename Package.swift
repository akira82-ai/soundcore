// swift-tools-version:6.0
import PackageDescription

// 录音豆协议层 BeanKit 拉自 beanpod，PROTOCOL.md 是它的协议笔记，不参与编译。
let package = Package(
    name: "Soundcore",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Soundcore", targets: ["Soundcore"]),
    ],
    targets: [
        .target(name: "BeanKit", exclude: ["PROTOCOL.md"]),
        .target(name: "SoundcoreKit", dependencies: ["BeanKit"]),
        .executableTarget(name: "Soundcore", dependencies: ["SoundcoreKit"], resources: [.process("Resources/录音豆本体.png"), .process("Resources/录音豆充电仓.png"), .copy("Resources/摘要编辑器")]),
        .testTarget(name: "BeanKitTests", dependencies: ["BeanKit"]),
        .testTarget(name: "SoundcoreKitTests", dependencies: ["SoundcoreKit"]),
    ]
)
