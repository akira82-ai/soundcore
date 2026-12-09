| 版本 | 日期 | 本次变更 |
|---|---|---|
| v1.0.0 | 2026-12-09 | 初版 |

# soundcore 开发参考

本文件记录技术方案、版本号规则和验证记录，不作为新需求的约束。需求和方案以用户确认的为准。

## 代码组织
| 序号 | 目录 | 放什么 |
|---|---|---|
| 1 | `Sources/BeanKit/` | 设备协议层：帧、命令、解析、握手和解密、Ogg 和 Opus。拉自豆仓，不依赖界面 |
| 2 | `Sources/BeanKit/PROTOCOL.md` | 录音豆协议笔记，每条带出处；不参与编译 |
| 3 | `Sources/SoundcoreKit/` | 核心库，放模型和控制器。不依赖界面，能单独测试 |
| 4 | `Sources/SoundcoreKit/Models/` | 模型层，按内容分子目录：`设备/` 放设备信息、文件列表和蓝牙传输；以后加 `录音/`（录音库和内容体系）、`服务/`（大模型接口、转写）、`日志/`。用到哪个建哪个 |
| 5 | `Sources/SoundcoreKit/Controllers/` | 控制器层：设备控制器、快传、录音库控制器、整理控制器、问答控制器。用到哪个建哪个 |
| 6 | `Sources/Soundcore/` | App：入口 `SoundcoreApp.swift` 和视图层 `Views/` |
| 7 | `Tests/BeanKitTests/` | 协议层的测试，不需要录音豆。控制器层的测试以后也放 `Tests/` 下 |
| 8 | `Scripts/` | `test.sh` 跑测试；打包脚本待建 |
| 9 | `NOTICE` | 拉进来的代码的出处和许可证 |

## 三层怎么分
项目按 MVC 分三层，依赖方向只有一个：视图 → 控制器 → 模型。

| 序号 | 层 | 管什么 | 放哪 | 不许做什么 |
|---|---|---|---|---|
| 1 | 模型 | 数据和规则：录音库、内容体系、设备信息和文件列表、大模型接口、转写、日志。设备连接的底层（协议、蓝牙传输）也在这里 | `Sources/BeanKit/`、`Sources/SoundcoreKit/Models/` | 不 import SwiftUI 和 AppKit，不知道控制器和视图的存在 |
| 2 | 控制器 | 编排：设备控制器管连接和同步的流程；各页面的控制器持有页面状态、接视图的操作、调模型 | `Sources/SoundcoreKit/Controllers/` | 不 import SwiftUI，不直接碰界面 |
| 3 | 视图 | SwiftUI 页面：读控制器的状态来显示，把操作转给控制器 | `Sources/Soundcore/Views/` | 不直接调 BeanKit 和蓝牙传输，不写业务判断 |

1. SwiftUI 没有 `UIViewController` 那种控制器类。控制器落实成 `@Observable` 的类，视图观察它。
2. 内容体系的分层（源、基础、第一层到第三层）是模型层内部的组织，和 MVC 的三层不是一回事。
3. 层的目录名用英文（`Models`、`Controllers`、`Views`），子目录和类型名用中文（`设备控制器`、`录音库`）。
4. 待办的类型按这套分：模型、控制器、视图。构建、打包、脚本、日志这类不算功能的归「工程」。

## 架构决定
带「沿用」的是上一轮做过的决定，2026-12-09 作者确认照旧。
| 序号 | 日期 | 决定 | 原因 |
|---|---|---|---|
| 1 | 2026-12-09 | 独立项目：不在 GitHub 上 fork，不指上游；需要的代码直接拉进来，出处记在 `NOTICE` | 沿用。作者的决定 |
| 2 | 2026-12-09 | 只拉协议层和蓝牙层。设备管理逻辑（豆仓 `Shared/BeanStore.swift` 的「连接、设备操作、收包、下载」四节，约 700 行）和 Wi‑Fi 快传（`App/WiFiSync.swift`）在豆仓里挂在录音库类上，抽出来再放进 `Sources/SoundcoreKit/Controllers/` | 原样拉会把豆仓的内容体系一起带进来 |
| 3 | 2026-12-09 | 拉进来的代码保持原样，只拆了三处长表达式，见下面「拉进来的代码」 | 这台 Mac 的编译器对一串数组相加类型检查超时 |
| 4 | 2026-12-09 | 包的平台从 macOS 15 起；不用 Xcode 工程，靠 Swift Package 构建，之后用脚本打成 `.app` | 作者的 Mac 只有 Command Line Tools |
| 5 | 2026-12-09 | 模块名先用英文：`Soundcore`（App）、`SoundcoreKit`（核心库）；`BeanKit` 是豆仓的原名 | 新写的代码注释和标识符用中文；模块名要不要改成中文由作者定 |
| 6 | 2026-12-09 | 按 MVC 规划，细则见「三层怎么分」 | 沿用。作者的决定。豆仓的 `BeanStore` 把设备、录音库、播放和界面提示堆在一个类里，抽出来的代码不照它原来的样子放 |
| 7 | 2026-12-09 | 语言用 Swift，不用 Rust | 沿用。耗时的地方在等蓝牙和网络，不在计算；录音豆那套代码是验证过的 Swift；SwiftUI 只能用 Swift 写 |
| 8 | 2026-12-09 | 蓝牙传输 `BLEClient.swift` 归模型层，放 `Sources/SoundcoreKit/Models/设备/` | 它和协议层一样是取数据的底层 |
| 9 | 2026-12-09 | App 入口在窗口出现后调一次 `NSApp.activate`，让自己到前台 | 从命令行直接启动的 SwiftUI App 不会自己到前台，上一轮实测看不到窗口 |
| 10 | 2026-12-09 | 日志全局统一，只保留最近一天。日志器放模型层，所有层都能写；密钥和音频内容不进日志 | 沿用。细则在对应的待办里定 |

## 上一轮的真机实测
代码已经删了，数字留着，给新一轮排期和验收参考。都是 2026-12-08 在作者的录音豆（固件 04.92）上测的。
| 序号 | 测的什么 | 结果 |
|---|---|---|
| 1 | 蓝牙下载 | 11 分钟的录音约 110 秒，约 6 倍速 |
| 2 | Wi‑Fi 快传 | 同一条 60 秒，约 900 KB/s。电脑真正断网约 21 秒，回到原来的网络约 12 秒后蓝牙回连。第一次加入热点可能卡满 25 秒被终止，第二次成功 |
| 3 | 放回充电盒 | 开盖、合盖十几秒蓝牙都不断。真断开要走远或等设备休眠 |
| 4 | 重启后回连 | 系统给设备的 UUID 可能变，要按记住的 MAC 认 |
| 5 | 从命令行直跑 | 裸进程的蓝牙权限、本地网络权限、切 Wi‑Fi 都没被拦，不用打临时 .app |
| 6 | 日志里的密钥 | 收包日志曾把密钥协商回包（0x2E 0x01）的前 96 字节写进文件，里面有共享密钥的一部分。这个回包只能记长度 |

## 版本号规则
- Patch：修复已有能力。
- Minor：新增向后兼容的用户能力。
- 破坏兼容性：0.x 阶段升 minor，在 Release 开头说明影响范围和迁移办法；进入 1.x 后升 major。
- 纯内部重构、测试、格式、注释不单独升版本；一次发布包含多类改动，按影响最大的那类升一次。
- 版本号写在：README.md 里「当前版本」那一行，加打包脚本里的 CFBundleShortVersionString。打包脚本待建，建好后以两处一致为准。

## 构建与验证
| 序号 | 用途 | 命令 |
|---|---|---|
| 1 | 构建 | `swift build` |
| 2 | 测试 | `Scripts/test.sh` |

## 拉进来的代码
出处和许可见 `NOTICE`。拉进来的是豆仓提交 0e883bb（2026-11-17）里的文件，和原文的差异只有下面三处，都是把一串数组相加拆成几句，结果不变。
| 序号 | 文件 | 改了什么 |
|---|---|---|
| 1 | `Sources/BeanKit/OggOpus.swift` | `page` 里拼页头的一行拆成五行 |
| 2 | `Tests/BeanKitTests/BeanKitTests.swift` | `fullPullAndDecryptRoundTrip` 里拼文件头的一行拆成四行 |
| 3 | `Tests/BeanKitTests/BeanKitTests.swift` | `wifiCommandsMatchOfficialClient` 里比对的期望值改成先拼进一个变量 |

没有拉进来的：`GetSeed.swift`（得到录音卡）、`Links.swift`（链接导入和字幕解析），以及 9 个测试。
| 序号 | 没拉的测试 | 个数 | 原因 |
|---|---|---|---|
| 1 | 链接导入（`findsLinksInsideShareText`、`sameWorkSameKey`、`parsesSubtitlesAndMergesRollingLines`） | 3 | 用的是 `Links.swift` |
| 2 | 得到录音卡（名字以 `getSeed` 开头的四个） | 4 | 用的是 `GetSeed.swift` |
| 3 | 读 Ogg 文件（`oggRoundTripsAndReadsTOC`、`decodesFFmpegOggOpus`） | 2 | 用的 `OggOpus.packets(fromOgg:)` 和 `samplesPerPacket` 定义在 `GetSeed.swift` 里；两个样本文件也跟着不拉 |

留下的是 13 个测试。

## 这台 Mac 上跑测试
`Scripts/test.sh` 处理了只有 Command Line Tools 时的两个问题，原因写在脚本开头的注释里。装了 Xcode 的分支在这台 Mac 上没有验证过。`swift test` 直接跑会报找不到模块，要用这个脚本。

## 验证记录
每条待办完成时记一节，标题带上编号和日期。

### 初始化：拉入协议层和蓝牙层（没有对应待办，2026-12-09）
- 改了什么：建了包和目录，拉入 `Sources/BeanKit/` 的 6 个 Swift 文件和协议笔记、`Sources/SoundcoreKit/Models/设备/BLEClient.swift`、13 个测试。
- 怎么验证的：`swift build` 通过；`Scripts/test.sh` 跑 13 个测试全过；App 入口启动过一次，辅助功能接口读到了 900×450 的窗口，看完就停了。
- 没验证的：`BLEClient.swift` 这一轮还没在真机上连过（上一轮的同一份代码真机验收通过）；窗口有没有到最前面没法验证，这台 Mac 没有截屏权限。
