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
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
        ),
        .target(name: "BeanKit", exclude: ["PROTOCOL.md"]),
        .target(name: "SoundcoreKit", dependencies: ["BeanKit"]),
        .executableTarget(name: "Soundcore", dependencies: ["SoundcoreKit", "Sparkle"],
            exclude: ["Resources/声笺.icns"],
            resources: [
                .process("Resources/录音豆本体.png"), .process("Resources/录音豆充电仓.png"),
                .process("Resources/声笺.png"), .copy("Resources/Lucide"), .copy("Resources/摘要编辑器"),
            ],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "BeanKitTests", dependencies: ["BeanKit"]),
        .testTarget(name: "SoundcoreKitTests", dependencies: ["SoundcoreKit"]),
    ]
)
