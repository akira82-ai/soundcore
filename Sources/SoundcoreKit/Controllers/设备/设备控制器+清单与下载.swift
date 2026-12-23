import BeanKit
import Foundation

/// 正在下载的那一条。
struct 一条下载 {
    /// 单条录音的上限 512 兆。设备的序号要是乱了，别让它把内存撑爆。
    static let 上限 = 512 * 1024 * 1024

    let 编号: UInt32
    /// 设备说要传多少字节音频。文件头还没到时，是清单里按时长估的。
    var 预期: Int
    var 解密器: FileDecryptor?
    /// 解密后的裸 Opus 帧，按切片的序号落位。
    var 数据 = Data()
    var 包数 = 0
    var 最后动静: Date
    var 续传次数 = 0
    /// 上次续传时已经收到多少字节，用来判断续传还有没有进展。
    var 续传时已有 = 0
    /// 带标记的切片序号：录音时在录音豆上按过标记键的位置。
    var 标记: Set<UInt32> = []
    /// 一片数据都没等到时，已经重新要过一次了。
    var 重新要过 = false

    init(编号: UInt32, 预期: Int, 最后动静: Date) {
        self.编号 = 编号
        self.预期 = 预期
        self.最后动静 = 最后动静
    }
}

extension 设备控制器 {
    // MARK: 清单

    public func 刷新清单() {
        日志.用户("刷新清单")
        Task { [weak self] in await self?.列清单() }
    }

    /// 向录音豆要整份清单。一页 10 条，满了就要下一页。哪一页没等到回包，这份清单就算不完整。
    func 列清单() async {
        guard 连接状态 == .已连上 else { return }
        // 下载的时候设备忙着传，不插队；等下载完了再列
        if 正在下载 != nil {
            清单要在下载后刷新 = true
            return
        }
        清单令牌 &+= 1
        let 令牌 = 清单令牌
        清单页 = []
        清单里的当前文件 = 0
        正在列清单 = true
        var 页 = 0
        while true {
            do {
                let 回 = try await 发(Command.listFiles(page: 页), 名字: "清单第 \(页) 页", 超时: 设备控制器.清单超时)
                // 等回包的时候可能又被要求列了一次，旧的那份到此为止，别把新的搅了
                guard 令牌 == 清单令牌 else { return }
                guard let 一页 = FileListPage(packet: 回) else { 清单结束(完整: false); return }
                清单页 += 一页.files
                if 一页.activeFileID != 0 { 清单里的当前文件 = 一页.activeFileID }
                guard 一页.hasMore, 页 < 200 else { 清单结束(完整: true); return }
                页 += 1
            } catch {
                guard 令牌 == 清单令牌 else { return }
                清单结束(完整: false)
                return
            }
        }
    }

    /// 完整 为假时清单只拿到一部分，不能拿它判断「哪些录音不见了」。
    func 清单结束(完整: Bool) {
        正在列清单 = false
        var 见过 = Set<UInt32>()
        // 新的排前面。编号就是开始录音那一刻的 Unix 秒
        let 远端 = 清单页.filter { 见过.insert($0.id).inserted }.sorted { $0.id > $1.id }
        let 这次 = Set(远端.map(\.id))

        if 清单里的当前文件 != 0 {
            当前录音编号 = 清单里的当前文件
            if 录音状态 == .没在录 {
                录音状态 = .暂停中
                本次起点 = 时钟()
                日志.常规("录音豆上有一条没结束的录音，编号 \(清单里的当前文件)")
            }
        } else if 录音状态 == .暂停中 {
            // 设备说没有开着的录音了：这条在录音豆那边已经结束
            日志.常规("录音 \(当前录音编号) 在录音豆上已经结束")
            结束计时()
            自动同步待办 = true
        }

        let 本机已有 = 录音库.已下载的录音()
        设备清单 = 远端.map { 文件 in
            // 本地这份比设备上的短（下载时它还在录），算没下载，等它重新下
            let 已下载 = 录音库.跳过同步(文件.id) || 正在存的.contains(文件.id) || (本机已有[文件.id].map { 文件.duration <= $0 + 1 } ?? false)
            let 没结束 = 文件.id == 当前录音编号 && 录音状态 != .没在录
            return 设备上的录音(文件: 文件, 已下载: 已下载, 没结束: 没结束)
        }
        let 没下的 = 设备清单.filter { !$0.已下载 }.count
        日志.常规("清单\(完整 ? "" : "（不完整）")：录音豆里 \(远端.count) 条，本机还没有 \(没下的) 条")

        if 完整 {
            let 不见的 = 台账.上次设备上的.subtracting(这次).subtracting(台账.本机删过的)
            if 要报不见了 {
                要报不见了 = false
                报不见了(不见的, 本机已有: Set(本机已有.keys))
            }
            台账.上次设备上的 = 这次
            台账.本机删过的.formIntersection(这次)
            存台账()
            列过清单 = true
        }
        尝试同步()
    }

    /// 上次在录音豆里的录音不见了，又不是本机删的。录音豆同一时间只连一台设备，多半是手机那边连过、同步走了。
    func 报不见了(_ 不见的: Set<UInt32>, 本机已有: Set<UInt32>) {
        let 没下载过的 = 不见的.subtracting(本机已有)
        不见的录音 = 不见的.sorted()
        不见的里没下载过的 = 没下载过的.count
        if 不见的.isEmpty {
            日志.常规("连上了，上次在录音豆里的录音都还在")
            return
        }
        let 编号们 = 不见的.sorted().map(String.init).joined(separator: " ")
        日志.常规("上次在录音豆里的 \(不见的.count) 条不在了，不是本机删的（其中 \(没下载过的.count) 条没下载过）：\(编号们)")
    }

    private func 存台账() {
        guard 当前台账可保存 else { return }
        do { try 台账.存(到: 当前台账文件) }
        catch {
            // 台账存不进去，下次比对可能把本机删的报成「不见了」。录音本身不受影响，记下来接着走
            日志.错误("\(error)")
            最近的问题 = .台账存不进去(原因: "\(error)")
        }
    }

    // MARK: 同步

    /// 清单和密钥都到了、没在录、没在下载，就把设备上有、本机没有的排队下载。
    /// 排着的不重复排。录完了再走到这里，排着但没开始的那条就接着下了。
    func 尝试同步() {
        guard !恢复锁定, 自动同步开启, 自动同步待办, 连接状态 == .已连上, 密钥已就绪, 列过清单, !正在列清单,
              正在下载 == nil else { return }
        // 正在录的时候不抢它的蓝牙，等它停了再同步。待办留着
        guard 录音状态 != .录音中 else { return }
        自动同步待办 = false
        let 待下 = 设备清单.filter { !$0.已下载 && !$0.没结束 && !正在存的.contains($0.id) }.map(\.id)
        if 待下.isEmpty {
            if 要报同步结果 {
                要报同步结果 = false
                日志.常规("录音都同步过了")
            }
            return
        }
        日志.常规("自动同步：设备上有 \(待下.count) 条本机没有")
        for 编号 in 待下 { 排队下载(编号, 自动: true) }
    }

    /// 这条现在能不能下载：连着、密钥好了、本机没有、设备上已经结束，也没在排队、下载或存盘。
    /// 界面的按钮照它置灰，真点下去能不能发也是它说了算。
    public func 可以下载(_ 编号: UInt32) -> Bool {
        !恢复锁定 && 连接状态 == .已连上 && 密钥已就绪 && !正在存的.contains(编号) && !下载队列.contains(编号)
            && 正在下载?.编号 != 编号 && !录音库.跳过同步(编号)
            && 设备清单.first(where: { $0.id == 编号 }).map { !$0.已下载 && !$0.没结束 } == true
    }

    /// 这条现在能不能从录音豆上删掉。设备上还没结束的那条不删。
    public func 可以删除(_ 编号: UInt32) -> Bool {
        连接状态 == .已连上 && 设备清单.first(where: { $0.id == 编号 }).map { !$0.没结束 } == true
    }

    func 刷新恢复后的下载状态() {
        let 已存 = 录音库.已下载的录音()
        设备清单 = 设备清单.map { 条目 in
            let 已下载 = 录音库.跳过同步(条目.id) || (已存[条目.id].map { 条目.文件.duration <= $0 + 1 } ?? false)
            return 设备上的录音(文件: 条目.文件, 已下载: 已下载, 没结束: 条目.没结束)
        }
    }

    public func 下载(_ 编号: UInt32) {
        日志.用户("下载 \(编号)")
        guard 可以下载(编号) else { return }
        排队下载(编号)
    }

    func 排队下载(_ 编号: UInt32, 自动: Bool = false) {
        guard !下载队列.contains(编号), 正在下载?.编号 != 编号, !正在存的.contains(编号) else { return }
        if 下载队列.isEmpty && 正在下载 == nil { 同步序号 = 0 }
        if 自动 { 自动下载编号.insert(编号) }
        下载队列.append(编号)
        开始下一条()
    }

    func 开始下一条() {
        guard !恢复锁定, 正在下载 == nil, 连接状态 == .已连上, !下载队列.isEmpty else { return }
        // 真机上录音的时候设备不传文件。正在录就先不下，等录完了清单回来再接着
        guard 录音状态 != .录音中 else {
            if !下载因录音停着 {
                下载因录音停着 = true
                日志.常规("正在录音，排着的 \(下载队列.count) 条等录完再下")
            }
            return
        }
        下载因录音停着 = false
        let 编号 = 下载队列.removeFirst()
        let 自动 = 自动下载编号.remove(编号) != nil
        // 排队期间清单可能变了（这条已经下过，或者开始录了），再核一遍
        guard !录音库.跳过同步(编号),
              let 条 = 设备清单.first(where: { $0.id == 编号 }), !条.已下载, !条.没结束 else {
            开始下一条()
            return
        }
        同步序号 += 1
        正在下载 = 一条下载(编号: 编号, 预期: 条.文件.audioBytes, 最后动静: 时钟())
        下载中 = 下载进度(编号: 编号, 已收: 0, 预期: 条.文件.audioBytes)
        日志.常规("开始下载 \(编号)，约 \(条.文件.duration) 秒的录音")
        Task { [weak self] in
            guard let self else { return }
            do { _ = try await self.发(Command.pullFile(编号), 名字: "要文件 \(编号)", 超时: 设备控制器.文件超时) }
            catch { self.没下载下来(编号, 原因: "\(error)") }
        }
        开始看门狗(编号, 自动: 自动)
    }

    /// 盯着正在下的这一条：断了数据多久算传完、多久重要一次、多久判失败。
    func 开始看门狗(_ 编号: UInt32, 自动: Bool) {
        看门狗 = Task { [weak self] in
            while let self, let 任务 = self.正在下载, 任务.编号 == 编号, !Task.isCancelled {
                let 静了 = self.时钟().timeIntervalSince(任务.最后动静)
                // 真机上录音一开始，设备就不再传了。没传全的这条不算失败：收起来排回队首，等录完了重新下
                if self.录音状态 == .录音中, !任务.数据.isEmpty, 静了 > 3,
                   任务.预期 > 0, Double(任务.数据.count) < Double(任务.预期) * 0.98 {
                    self.日志.常规("\(编号) 录音时设备不传了，只收到 \(任务.数据.count * 100 / 任务.预期)%，等录完再下")
                    self.收掉下载()
                    self.同步序号 -= 1
                    if !自动 || self.自动同步开启 {
                        if 自动 { self.自动下载编号.insert(编号) }
                        self.下载队列.insert(编号, at: 0)
                    }
                    self.下一条()
                    return
                }
                if !任务.数据.isEmpty, 静了 > 3 {
                    self.日志.常规("\(编号) 3 秒没有新数据，按传完处理")
                    self.传完()
                    return
                }
                if 任务.数据.isEmpty, !任务.重新要过, 静了 > 5 {
                    // 设备刚传完上一条，紧接着要下一条时常常只回一个文件头就没下文，隔几秒再要一次就正常
                    var 再 = 任务
                    再.重新要过 = true
                    再.最后动静 = self.时钟()
                    self.正在下载 = 再
                    self.日志.常规("\(编号) 没等到数据，再要一次")
                    // 再要一次也没等到就等 20 秒那条规则收场
                    do { _ = try await self.发(Command.pullFile(编号), 名字: "要文件 \(编号)", 超时: 设备控制器.文件超时) } catch {}
                } else if 静了 > 20 {
                    self.没下载下来(编号, 原因: 任务.数据.isEmpty ? "20 秒里设备没有回传数据" : "传到一半停了，20 秒没有新数据")
                    return
                }
                await self.等待(1)
            }
        }
    }

    func 收掉下载() {
        看门狗?.cancel()
        看门狗 = nil
        正在下载 = nil
        下载中 = nil
    }

    /// 正在下的这一条不下了，换下一条。
    func 没下载下来(_ 编号: UInt32, 原因: String) {
        guard 正在下载?.编号 == 编号 else { return }
        收掉下载()
        这条没下成(编号, 原因: 原因)
        下一条()
    }

    /// 记下这一条没下成。录音还在录音豆里，没有丢。
    func 这条没下成(_ 编号: UInt32, 原因: String) {
        日志.错误("\(编号) 没下载下来：\(原因)。录音还在录音豆里")
        最近的问题 = .没下载下来(编号: 编号, 原因: 原因)
    }

    /// 队列里还有就接着下；没有了，看看有没有等着要刷的清单。
    func 下一条() {
        guard 下载队列.isEmpty else {
            // 让设备歇一秒半再要下一条，不然它容易只回文件头
            Task { [weak self] in
                await self?.等待(1.5)
                self?.开始下一条()
            }
            return
        }
        if 清单要在下载后刷新 {
            清单要在下载后刷新 = false
            Task { [weak self] in await self?.列清单() }
        } else if 自动同步开启 && 自动同步待办 {
            Task { [weak self] in
                await self?.等待(1.5)
                self?.尝试同步()
            }
        }
    }

    // MARK: 设备传过来的

    func 收到文件头(_ 包: Packet) {
        guard var 任务 = 正在下载 else { return }
        guard 包.raw.count >= 97 else { 没下载下来(任务.编号, 原因: "文件头不完整，只有 \(包.raw.count) 字节"); return }
        // 整帧第 95 字节是结果码：0 正常，1 文件不存在，2 文件错误，3 已经传完
        if 包.raw[95] != 0 {
            没下载下来(任务.编号, 原因: "文件头的结果码是 \(包.raw[95])（1 文件不存在，2 文件错误，3 已经传完）")
            return
        }
        guard let 头 = FileHead(packet: 包) else { 没下载下来(任务.编号, 原因: "文件头认不出"); return }
        // 不是这一条的头（比如上一次没取消干净），不管它
        guard 头.fileID == 任务.编号 else { return }
        guard let 解密器 = 密钥.fileDecryptor(head: 头) else {
            没下载下来(任务.编号, 原因: "文件密钥解不开，多半是密钥没协商成功")
            return
        }
        if let 字节 = 头.audioBytes { 任务.预期 = 字节 }
        任务.解密器 = 解密器
        任务.最后动静 = 时钟()
        正在下载 = 任务
        下载中 = 下载进度(编号: 任务.编号, 已收: 任务.数据.count, 预期: 任务.预期)
    }

    /// 切片一条录音有几万片，不每片都记：第 1 片和之后每 100 片记一次收包，再带一行进度。
    func 记切片进度(_ 包: Packet) {
        guard var 任务 = 正在下载 else {
            蓝牙日志.收包(包)
            return
        }
        任务.包数 += 1
        正在下载 = 任务
        if 任务.包数 == 1 || 任务.包数 % 100 == 0 {
            蓝牙日志.收包(包)
            日志.调试("下载 \(任务.编号)：第 \(任务.包数) 包，已收 \(任务.数据.count) / \(任务.预期) 字节")
        }
    }

    func 收到切片(_ 包: Packet) {
        guard var 任务 = 正在下载, let 解密器 = 任务.解密器 else {
            if let 任务 = 正在下载 { 没下载下来(任务.编号, 原因: "切片来了，文件密钥还没解开") }
            return
        }
        for 片 in Slice.parse(包) {
            if 片.marked { 任务.标记.insert(片.sequence) }
            let 明文 = 解密器.decrypt(片.data, sequence: 片.sequence)
            // 按序号落位：丢包处留空，重传的覆盖原位置
            guard 片.offset < 一条下载.上限 else { continue }
            if 片.offset > 任务.数据.count { 任务.数据.append(Data(count: 片.offset - 任务.数据.count)) }
            if 片.offset == 任务.数据.count {
                任务.数据.append(contentsOf: 明文)
            } else {
                let 到 = min(片.offset + 明文.count, 任务.数据.count)
                任务.数据.replaceSubrange(片.offset..<到, with: 明文.prefix(到 - 片.offset))
            }
        }
        任务.最后动静 = 时钟()
        正在下载 = 任务
        下载中 = 下载进度(编号: 任务.编号, 已收: 任务.数据.count, 预期: 任务.预期)
        if 任务.预期 > 0, 任务.数据.count >= 任务.预期 { 传完() }
    }

    func 设备说传完了(_ 包: Packet) {
        guard var 任务 = 正在下载 else { return }
        // 中途暂停过的录音，设备传到一段的结尾就会报「传完了」。没拿全就从断点接着要，
        // 直到拿全，或者续传也不再有新数据为止。
        let 拿全 = 任务.预期 > 0 ? Double(任务.数据.count) >= Double(任务.预期) * 0.98 : true
        if !拿全, 任务.数据.count > 任务.续传时已有, 任务.续传次数 < 200 {
            任务.续传次数 += 1
            任务.续传时已有 = 任务.数据.count
            任务.最后动静 = 时钟()
            正在下载 = 任务
            日志.常规("\(任务.编号) 还没传全（\(任务.数据.count) / \(任务.预期) 字节），第 \(任务.续传次数) 次续传")
            let 编号 = 任务.编号
            let 偏移 = UInt32(任务.数据.count / 160 * 166)
            Task { [weak self] in
                // 续传的请求发不出去就等看门狗按「没新数据」收场，发 那边记过一行错误
                do { _ = try await self?.发(Command.pullFile(编号, offset: 偏移), 名字: "要文件 \(编号) 续传", 超时: 设备控制器.文件超时) }
                catch {}
            }
        } else {
            传完()
        }
    }

    // MARK: 传完

    func 传完() {
        guard let 任务 = 正在下载 else { return }
        收掉下载()
        let 可用 = 任务.数据.count / OggOpus.frameSize * OggOpus.frameSize
        日志.常规("下载结束：\(任务.编号)，\(任务.包数) 个切片包，收到 \(任务.数据.count) / \(任务.预期) 字节")

        // 先判这条收没收到。没收到就不存，也不算失败到底：录音还在录音豆里，以后还会再试
        var 没成的原因: String?
        if 可用 == 0 { 没成的原因 = "这条录音是空的" }
        else if 任务.预期 > 0, Double(任务.数据.count) < Double(任务.预期) * 0.95 {
            没成的原因 = "没传完整，只收到 \(任务.数据.count * 100 / 任务.预期)%"
        }
        if let 没成的原因 { 这条没下成(任务.编号, 原因: 没成的原因) }
        guard 可用 > 0, 没成的原因 == nil else {
            下一条()
            return
        }

        // 存盘费的是这台 Mac 的功夫，不占蓝牙：先去要下一条，存盘在后台同时做
        正在存的.insert(任务.编号)
        下一条()
        Task { [weak self] in
            guard let self else { return }
            do {
                let 存的 = try await self.日志.记接口调用("存入录音库 \(任务.编号)") { [self] in
                    try await self.存起来(任务, 可用: 可用)
                }
                self.日志.常规("\(存的.编号) 已存好：\(String(format: "%.1f", 存的.时长)) 秒，\(存的.标记.count) 个重点标记")
                self.标成已下载(任务.编号)
                // 之前报过这条没下载下来，现在好了，那句过时的话撤掉
                if case .没下载下来(let 报的, _)? = self.最近的问题, 报的 == 存的.编号 { self.最近的问题 = nil }
            } catch {
                // 存失败那一下 记接口调用 已经记过一行错误
                self.这条没下成(任务.编号, 原因: "没存进录音库，\(error)")
            }
            self.正在存的.remove(任务.编号)
        }
    }

    /// 把收齐的解密音频和标记交给录音库。电脑上点的标记到这时并进去。
    func 存起来(_ 任务: 一条下载, 可用: Int) async throws -> 下载好的录音 {
        // 切片序号 × 20 毫秒，就是它在录音里的位置
        var 标记 = 任务.标记.map { Double($0) * 0.02 }
        let 开始时间 = RemoteFile(id: 任务.编号, durationMs: 0).startDate
        if let 位置 = 待并入的标记.firstIndex(where: { 段 in
            // 先对编号；录音豆没报编号的那些，按开始时间对，差 15 秒以内算同一次
            段.文件 == 任务.编号 || (开始时间.map { abs($0.timeIntervalSince(段.开始)) < 15 } ?? false)
        }) {
            标记 += 待并入的标记.remove(at: 位置).标记
        }
        let 时长 = Double(可用 / OggOpus.frameSize) * 0.02
        let 录音 = 下载好的录音(编号: 任务.编号, 开始时间: 开始时间, 时长: 时长,
                              标记: 设备控制器.合并标记(标记.filter { $0 <= 时长 + 1 }),
                              音频: 任务.数据.prefix(可用))
        try await 录音库.收下(录音)
        return 录音
    }

    private func 标成已下载(_ 编号: UInt32) {
        guard let 位置 = 设备清单.firstIndex(where: { $0.id == 编号 }) else { return }
        let 条 = 设备清单[位置]
        设备清单[位置] = 设备上的录音(文件: 条.文件, 已下载: true, 没结束: 条.没结束)
    }

    // MARK: 删除

    /// 从录音豆上删掉一条录音。删了就没了，界面上要先问一句。正在录的那条设备不肯删。
    public func 从录音豆删除(_ 编号: UInt32) {
        日志.用户("从录音豆删除 \(编号)")
        guard 可以删除(编号) else { return }
        // 先记下来并落盘，下次比对才不会把它报成「不见了」；设备不肯删再撤回
        台账.本机删过的.insert(编号)
        存台账()
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.发(Command.deleteFile(编号), 名字: "删除 \(编号)")
            } catch {
                // 没删掉那一下 发 已经记过一行错误
                self.台账.本机删过的.remove(编号)
                self.存台账()
                self.最近的问题 = .没删掉(编号: 编号, 原因: "\(error)")
                return
            }
            self.日志.常规("录音豆已删除 \(编号)")
            if case .没删掉(let 报的, _)? = self.最近的问题, 报的 == 编号 { self.最近的问题 = nil }
            self.设备清单.removeAll { $0.id == 编号 }
            await self.列清单()
        }
    }
}
