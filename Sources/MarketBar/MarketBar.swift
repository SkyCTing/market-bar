import AppKit
import Foundation

enum GoldProvider: Int, CaseIterable {
    case zheShang = 1
    case minSheng = 2

    var displayName: String {
        switch self {
        case .zheShang:
            return "浙商积存金"
        case .minSheng:
            return "民生积存金"
        }
    }

    var shortName: String {
        switch self {
        case .zheShang:
            return "浙商"
        case .minSheng:
            return "民生"
        }
    }

    var url: URL {
        switch self {
        case .zheShang:
            return URL(string: "https://api.jdjygold.com/gw2/generic/produTools/h5/m/getGoldPrice?goldCode=CZB-JCJ")!
        case .minSheng:
            return URL(string: "https://ms.jr.jd.com/gw2/generic/CreatorSer/newh5/m/getFirstRelatedProductInfo?reqData=%7B%22circleId%22%3A%2213245%22%2C%22invokeSource%22%3A5%2C%22productId%22%3A%2221001001000001%22%7D")!
        }
    }
}

enum RefreshIntervalOption: Double, CaseIterable {
    case one = 1
    case two = 2
    case five = 5
    case ten = 10

    var title: String {
        "\(Int(rawValue)) 秒"
    }
}

/// 人物冒完气泡之后、等多久才弹置顶模态框（只在两种提醒方式都勾时才有意义）。
///
/// 用户 2026-09-25 反馈 60 秒太久，默认改成 30 秒，并且做成可调。
enum ReminderAcknowledgeOption: Double, CaseIterable {
    case ten = 10
    case fifteen = 15
    case thirty = 30
    case fortyFive = 45
    case sixty = 60
    case ninety = 90
    case twoMinutes = 120

    static let defaultOption: ReminderAcknowledgeOption = .thirty

    var title: String {
        guard rawValue >= 60 else { return "\(Int(rawValue)) 秒" }
        let minutes = Int(rawValue) / 60
        let remainder = Int(rawValue) % 60
        // 整除才说「N 分钟」，否则 90 秒会被说成「1 分钟」
        return remainder == 0 ? "\(minutes) 分钟" : "\(minutes) 分 \(remainder) 秒"
    }
}

struct ZheShangResponse: Decodable {
    let resultData: ResultData?

    struct ResultData: Decodable {
        let data: DataNode?
    }

    struct DataNode: Decodable {
        let lastPrice: Double?
        let raise: Double?
        let raisePercent: Double?
    }
}

struct MinShengResponse: Decodable {
    let resultData: ResultData?

    struct ResultData: Decodable {
        let data: DataNode?
    }

    struct DataNode: Decodable {
        let minimumPriceValue: String?
        let rateValue: String?
        let dayFluctuateNum: String?
    }
}

struct PriceInfo {
    let price: Double
    let changeAmount: String   // e.g. "-4.22" or "+4.22"
    let changePercent: String  // e.g. "-0.44%" or "+0.44%"
    let isNegative: Bool?

    static let empty = PriceInfo(price: 0, changeAmount: "0.00", changePercent: "0.00%", isNegative: nil)
}

// MARK: - Market Quote API Response

struct MarketQuoteResponse: Decodable {
    let resultData: ResultData?

    struct ResultData: Decodable {
        let data: [QuoteItem]?
    }

    struct QuoteItem: Decodable {
        let uniqueCode: String?
        let name: String?
        let lastPrice: Double?
        let raise: Double?
        let raisePercent: Double?
    }
}

struct MarketData {
    let londonGold: QuoteRow       // XAUUSD
    let goldTD: QuoteRow           // Au(T+D)
    let usdCnh: QuoteRow           // USDCNH
    let dollarIndex: QuoteRow      // DXY
    let convertedPrice: Double     // 伦敦金换算价 (¥/g)
    let premium: Double            // 溢价金额 (¥/g)

    struct QuoteRow {
        let name: String
        let price: String
        let raise: Double
        let raisePercent: Double
    }

    static let empty = MarketData(
        londonGold: QuoteRow(name: "伦敦金", price: "--", raise: 0, raisePercent: 0),
        goldTD: QuoteRow(name: "黄金T+D", price: "--", raise: 0, raisePercent: 0),
        usdCnh: QuoteRow(name: "离岸人民币", price: "--", raise: 0, raisePercent: 0),
        dollarIndex: QuoteRow(name: "美元指数", price: "--", raise: 0, raisePercent: 0),
        convertedPrice: 0,
        premium: 0
    )
}

// MARK: - 自选清单

/// 悬浮面板「自选行情」分区的标的清单。
/// 运行时从配置文件读（`~/Library/Application Support/MarketBar/watchlist.json`），
/// 默认值见 `WatchlistConfig.default`；菜单里「重新载入配置」可刷新。
enum StockWatchlist {
    struct Entry: Sendable {
        let code: String
        let name: String
    }

    /// 启动时写一次，之后只在主线程通过 reload() 改
    nonisolated(unsafe) static var entries: [Entry] = loadEntries()

    static var codes: [String] { entries.map(\.code) }

    static var url: URL {
        URL(string: "https://qt.gtimg.cn/q=" + entries.map(\.code).joined(separator: ","))!
    }

    static func loadEntries() -> [Entry] {
        WatchlistConfig.load().watchlist.map { Entry(code: $0.code, name: $0.name) }
    }

    static func reload() {
        entries = loadEntries()
    }
}

/// 单只标的的行情。价格/涨跌字段与 `MarketData.QuoteRow` 一一对应，
/// 因此面板的 `formatValueWithPercent` 与 `raisedColor` 可以直接复用。
/// 取字段并当价格格式化；越界或不是正数一律 "--"（沿用价格列的哨兵约定）
private func stockPriceText(_ raw: String?) -> String {
    guard let raw, let value = Double(raw), value.isFinite, value > 0 else { return "--" }
    return raw
}

struct StockQuote: Sendable {
    let code: String
    let name: String
    /// 已格式化价格字符串，`"--"` 表示无数据（沿用 `QuoteRow.price` 的哨兵约定）
    let price: String
    let raise: Double
    /// ⚠️ 小数：0.0029 表示 0.29%
    let raisePercent: Double
    /// 今日累计成交量（手）
    let volume: Double
    /// 行情时间戳所属的交易日 `2026-09-23`；解析失败为空串
    let sessionDate: String
    /// 腾讯原始时间戳按标的所属市场的当地时间解析；缺失时不冒充实时行情
    var quotedAt: Date? = nil
    /// 当日最高价（已格式化，`"--"` 表示无数据）
    var high: String = "\u{002D}\u{002D}"
    /// 当日最低价
    var low: String = "\u{002D}\u{002D}"

    /// 「最高 41.08 · 最低 40.60」；两个都没有时返回 nil（别显示一行「最高 --」）
    var highLowText: String? {
        let hasHigh = high != "--"
        let hasLow = low != "--"
        guard hasHigh || hasLow else { return nil }

        var parts: [String] = []
        if hasHigh { parts.append("最高 \(high)") }
        if hasLow { parts.append("最低 \(low)") }
        return parts.joined(separator: " · ")
    }

    /// 数值价格。`price` 是已格式化的字符串，`"--"` 表示无数据 ——
    /// 阈值比较要用数值，别在每个判定点各写一遍 `Double(...)` 加哨兵判断
    var numericPrice: Double? {
        guard price != "--", let value = Double(price), value.isFinite, value > 0 else { return nil }
        return value
    }

    static func placeholder(
        code: String,
        name: String,
        volume: Double = 0,
        sessionDate: String = "",
        quotedAt: Date? = nil
    ) -> StockQuote {
        StockQuote(
            code: code,
            name: name,
            price: "--",
            raise: 0,
            raisePercent: 0,
            volume: volume,
            sessionDate: sessionDate,
            quotedAt: quotedAt
        )
    }
}

final class GoldPriceService: Sendable {
    private let session: URLSession

    private let marketQuoteURL = URL(string: "https://ms.jr.jd.com/gw2/generic/jdtwt/h5/m/getSimpleQuoteUseUniqueCodes?reqData=%7B%22ticket%22%3A%22gold-price-h5%22%2C%22uniqueCodes%22%3A%5B%22WG-XAUUSD%22%2C%22SGE-Au(T%2BD)%22%2C%22FX-USDCNH%22%2C%22FX-DXY%22%5D%7D")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchPriceInfo(for provider: GoldProvider) async -> PriceInfo {
        var request = URLRequest(url: provider.url)
        request.timeoutInterval = 5

        do {
            let (data, _) = try await session.data(for: request)
            switch provider {
            case .zheShang:
                return try decodeZheShang(from: data)
            case .minSheng:
                return try decodeMinSheng(from: data)
            }
        } catch {
            return .empty
        }
    }

    func fetchMarketData(currentGoldPrice: Double) async -> MarketData {
        var request = URLRequest(url: marketQuoteURL)
        request.timeoutInterval = 5

        do {
            let (data, _) = try await session.data(for: request)
            let response = try JSONDecoder().decode(MarketQuoteResponse.self, from: data)
            guard let items = response.resultData?.data else { return .empty }

            var xauusd: MarketQuoteResponse.QuoteItem?
            var auTD: MarketQuoteResponse.QuoteItem?
            var usdcnh: MarketQuoteResponse.QuoteItem?
            var dxy: MarketQuoteResponse.QuoteItem?

            for item in items {
                switch item.uniqueCode {
                case "WG-XAUUSD": xauusd = item
                case "SGE-Au(T+D)": auTD = item
                case "FX-USDCNH": usdcnh = item
                case "FX-DXY": dxy = item
                default: break
                }
            }

            func makeRow(_ item: MarketQuoteResponse.QuoteItem?, decimals: Int = 2) -> MarketData.QuoteRow {
                guard let item else { return MarketData.QuoteRow(name: "--", price: "--", raise: 0, raisePercent: 0) }
                let priceStr = String(format: "%.\(decimals)f", item.lastPrice ?? 0)
                return MarketData.QuoteRow(
                    name: item.name ?? "--",
                    price: priceStr,
                    raise: item.raise ?? 0,
                    raisePercent: item.raisePercent ?? 0
                )
            }

            let londonGoldPrice = xauusd?.lastPrice ?? 0
            let exchangeRate = usdcnh?.lastPrice ?? 0

            // 伦敦金换算价 = XAUUSD / 31.1035 * USDCNH
            let converted = londonGoldPrice > 0 && exchangeRate > 0
                ? londonGoldPrice / 31.1035 * exchangeRate
                : 0

            // 溢价 = 黄金T+D - 换算价
            let auTDPrice = auTD?.lastPrice ?? 0
            let premium = converted > 0 && auTDPrice > 0
                ? auTDPrice - converted
                : 0

            return MarketData(
                londonGold: makeRow(xauusd, decimals: 2),
                goldTD: makeRow(auTD, decimals: 2),
                usdCnh: makeRow(usdcnh, decimals: 4),
                dollarIndex: makeRow(dxy, decimals: 3),
                convertedPrice: converted,
                premium: premium
            )
        } catch {
            return .empty
        }
    }

    /// 拉取 `StockWatchlist` 里所有标的的行情。返回的字典可能缺项（接口没返回该代码、
    /// 或该标的停牌），缺的项由调用方回落到 `StockQuote.placeholder`。
    /// ⚠️ 清单必须由调用方**在主线程取好快照**再传进来。
    ///
    /// 这个方法体跑在协作线程池上（`async let` 起的），而 `StockWatchlist.entries`
    /// 是主线程可随时改写的全局变量（保存配置就改），在后台直接读它是真实的数据竞争 ——
    /// 最坏情况下读到正在释放的数组缓冲，拼出的 URL 会让 `URL(string:)!` 崩掉。
    func fetchStockQuotes(codes: [String], fallback: [StockWatchlist.Entry]) async -> [String: StockQuote] {
        guard let url = URL(string: "https://qt.gtimg.cn/q=" + codes.joined(separator: ",")) else {
            return [:]
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5

        do {
            let (data, _) = try await session.data(for: request)
            return Self.parseStockQuotes(data, watchlist: fallback)
        } catch {
            return [:]
        }
    }

    /// 解析腾讯行情 `qt.gtimg.cn` 的响应。每行形如
    /// `v_sh512170="1~医疗ETF华宝~512170~0.349~…~<30 时间>~<31 涨跌>~<32 涨跌幅%>~…";`
    /// 记录之间用 `";\n"` 分隔（第二条起每段以换行开头），所以按清单里的代码
    /// 逐个定位锚点，而不是按 `;` 切分。
    static func parseStockQuotes(_ data: Data, watchlist: [StockWatchlist.Entry]) -> [String: StockQuote] {
        // 响应含 GBK 编码的中文名称。ISO-8859-1 把每个字节一一映射成字符，对要读的
        // ASCII 数字字段是无损的；换成 .utf8 会整段返回 nil，导致全部标的一直显示 "--"。
        let text = String(data: data, encoding: .isoLatin1) ?? ""

        var quotes: [String: StockQuote] = [:]
        for entry in watchlist {
            guard let keyRange = text.range(of: "v_\(entry.code)=\"") else { continue }
            let rest = text[keyRange.upperBound...]
            guard let bodyEnd = rest.firstIndex(of: "\"") else { continue }
            let fields = rest[rest.startIndex..<bodyEnd].components(separatedBy: "~")

            // 字段不足或内容错位（无效代码只会返回 v_pv_none_match="1"）时跳过
            guard fields.count > 32,
                  let market = StockMarket.forCode(entry.code) else { continue }
            let quotedCode = fields[2]
            let matches: Bool
            switch market {
            case .mainland, .hongKong:
                matches = quotedCode == String(entry.code.dropFirst(2))
            case .unitedStates:
                matches = StockMarket.usSymbol(from: quotedCode) == String(entry.code.dropFirst(2))
            }
            guard matches else { continue }

            // 成交量和交易日要在「价格为 0 就占位」那道 guard 之前取：
            // 否则停牌行的 sessionDate 为空，日线缓存的键就永远是空的，永远不会去拉。
            let volume = Double(fields[6]) ?? 0
            let sessionDate = TradingSession.sessionDate(fromQuoteTimestamp: fields[30]) ?? ""
            let quotedAt = market.quoteTime(from: fields[30])

            // 停牌、未开盘或数据异常时价格是 0.000 / 空，回落到 "--" 占位
            guard let price = Double(fields[3]), price.isFinite, price > 0 else {
                quotes[entry.code] = .placeholder(
                    code: entry.code,
                    name: entry.name,
                    volume: volume,
                    sessionDate: sessionDate,
                    quotedAt: quotedAt
                )
                continue
            }

            // [33] 最高 / [34] 最低 —— 沪深、港股、美股三个市场都是这两个位置（实测过）
            quotes[entry.code] = StockQuote(
                code: entry.code,
                name: entry.name,
                price: fields[3],
                raise: Double(fields[31]) ?? 0,
                raisePercent: (Double(fields[32]) ?? 0) / 100,  // 接口给的是百分数，面板要小数
                volume: volume,
                sessionDate: sessionDate,
                quotedAt: quotedAt,
                // [33] 最高 / [34] 最低 —— 沪深、港股、美股三个市场都是这两个位置
                //（实测：sh600036 → 41.08/40.60，hk00700 → 447.0/439.6，usAAPL → 341.67/334.53）
                high: stockPriceText(fields.indices.contains(33) ? fields[33] : nil),
                low: stockPriceText(fields.indices.contains(34) ? fields[34] : nil)
            )
        }
        return quotes
    }

    /// 法定节假日（timor.tech 的年接口，含调休补班信息）。
    /// 只用来判断「今天是不是交易日」和取节日名，拉不到就退化为只按周末判断。
    /// 一次请求同时取回：法定节假日（日期 → 节日名）与调休补班日（这些日子要照常提醒）
    func fetchHolidays(year: Int) async -> (holidays: [String: String], makeupWorkdays: Set<String>) {
        guard let url = URL(string: "https://timor.tech/api/holiday/year/\(year)") else { return ([:], []) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        do {
            let (data, _) = try await session.data(for: request)
            return (MarketCalendar.parseHolidays(data), MarketCalendar.parseMakeupWorkdays(data))
        } catch {
            return ([:], [])
        }
    }

    /// 日线接口。一次只能一只（多个代码用 `;` 或 `,` 拼接都会返回 param error，实测过），
    /// 且用 kline/kline 而不是 fqkline/get：后者对部分代码返回 `day`、对另一部分返回 `qfqday`，
    /// 键不稳定；而成交量复权与否完全一致（比对过 320 个交易日），所以取键稳定的这个。
    private static let dailyBarsBase = "https://web.ifzq.gtimg.cn/appstock/app/kline/kline?param="

    static func dailyBarsURL(code: String, days: Int = 5) -> URL? {
        guard WatchlistDraft.isValidCode(code) else { return nil }
        return URL(string: "\(dailyBarsBase)\(code),day,,,\(days)")
    }

    /// 拉一只标的最近若干根日线，用来取「昨日全天量」
    func fetchDailyBars(code: String, days: Int = 5) async -> [StockDailyBar] {
        guard let url = Self.dailyBarsURL(code: code, days: days) else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 5

        do {
            let (data, _) = try await session.data(for: request)
            return Self.parseDailyBars(data, code: code)
        } catch {
            return []
        }
    }

    /// 并发拉多只（串行最坏 16 × 5 秒）。失败的代码不进结果，调用方显示 "--"，等下次会话日变化时重试。
    func fetchDailyBars(codes: [String], days: Int = 5) async -> [String: [StockDailyBar]] {
        await withTaskGroup(of: (String, [StockDailyBar]).self) { group in
            for code in codes {
                group.addTask { (code, await self.fetchDailyBars(code: code, days: days)) }
            }
            var result: [String: [StockDailyBar]] = [:]
            for await (code, bars) in group where !bars.isEmpty {
                result[code] = bars
            }
            return result
        }
    }

    static func parseDailyBars(_ data: Data, code: String) -> [StockDailyBar] {
        guard let response = try? JSONDecoder().decode(DailyKlineResponse.self, from: data),
              let rows = response.data?[code]?.day else { return [] }

        return rows.compactMap { row in
            guard row.count >= 6,
                  let date = row[0].stringValue,
                  let volumeText = row[5].stringValue,
                  let volume = Double(volumeText) else { return nil }
            return StockDailyBar(date: date, volume: volume)
        }
    }

    private struct DailyKlineResponse: Decodable {
        let data: [String: Node]?

        struct Node: Decodable {
            let day: [[JSONScalar]]?
        }
    }

    /// 日线每根通常是 6 个字符串，但个别标的（如 sz301609、sz300803）末尾会多带一个
    /// 对象元素 `{"nd":"2026…"}`。用宽松标量解码，否则 `[[String]]` 会整段解析失败，
    /// 那几只标的的昨日量就永远是空的。
    private enum JSONScalar: Decodable {
        case text(String)
        case other

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(String.self) {
                self = .text(value)
            } else if let value = try? container.decode(Double.self) {
                self = .text(String(value))
            } else {
                self = .other
            }
        }

        var stringValue: String? {
            if case .text(let value) = self { return value }
            return nil
        }
    }

    private func decodeZheShang(from data: Data) throws -> PriceInfo {
        let response = try JSONDecoder().decode(ZheShangResponse.self, from: data)
        let node = response.resultData?.data
        let price = node?.lastPrice ?? 0
        let raise = node?.raise ?? 0
        let raisePercent = node?.raisePercent ?? 0

        // Truncate raisePercent * 100 to 2 decimal places (not round)
        let pctValue = raisePercent * 100
        let truncated = (pctValue * 100).rounded(.towardZero) / 100
        let percentStr = String(format: "%.2f%%", truncated)
        let amountStr = String(format: "%.2f", raise)
        let isNeg = raise < 0 ? true : (raise > 0 ? false : nil)

        return PriceInfo(price: price, changeAmount: amountStr, changePercent: percentStr, isNegative: isNeg)
    }

    private func decodeMinSheng(from data: Data) throws -> PriceInfo {
        let response = try JSONDecoder().decode(MinShengResponse.self, from: data)
        let node = response.resultData?.data
        let price: Double
        if let value = node?.minimumPriceValue {
            price = Double(value) ?? 0
        } else {
            price = 0
        }
        let percentStr = node?.rateValue ?? "0.00%"
        let amountStr = node?.dayFluctuateNum ?? "0.00"

        // Determine direction from the amount string
        let isNeg: Bool?
        if amountStr.hasPrefix("-") {
            isNeg = true
        } else if let val = Double(amountStr), val > 0 {
            isNeg = false
        } else {
            isNeg = nil
        }

        return PriceInfo(price: price, changeAmount: amountStr, changePercent: percentStr, isNegative: isNeg)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let service = GoldPriceService()
    private let stockTrendService = StockTrendService()
    private lazy var goldHistoryRecorder = GoldHistoryRecorder { [service] provider in
        await service.fetchPriceInfo(for: provider)
    }
    private var goldTrendController: GoldTrendWindowController?
    private var stockKlineController: StockKlineWindowController?
    private let floatingCharacterController = FloatingCharacterController()

    private var selectedProvider: GoldProvider = .zheShang
    private var refreshInterval: RefreshIntervalOption = .one
    /// 气泡到弹窗的等待时间（用户可调，默认 30 秒）
    private var reminderAcknowledge: ReminderAcknowledgeOption = .defaultOption
    private var timer: Timer?
    private var currentPrice: Double = 0
    private var currentPriceInfo: PriceInfo = .empty
    private var currentMarketData: MarketData = .empty
    private var currentStockQuotes: [String: StockQuote] = [:]
    /// 各标的最近的日线，用来取「昨日全天量」。一个交易日内是常量，所以按会话日缓存。
    private var dailyBars: [String: [StockDailyBar]] = [:]
    private var dailyBarsSessionKey = ""
    private var isLoadingDailyBars = false
    private var nextDailyBarsRetry = Date.distantPast
    private var quoteRefreshGate = QuoteRefreshGate()
    private var lastUpdateTime: Date?

    // Hover panel
    private var hoverPanel: HoverPanel?
    /// 右键人物弹出的 AI 聊天窗（懒创建）
    private var chatController: ClaudeChatController?
    private let aiSignController = AISignController()
    /// 检查更新（手动点 + 每天自动一次，自动的可以在菜单里关掉）
    private let appUpdate = AppUpdateController()
    /// 会议模式：手动开关，开着的时候四个「会露出来」的地方全压住
    private let meetingMode = MeetingMode()
    /// 「自选与持仓」配置窗口（懒创建）
    private var watchlistSettings: WatchlistSettingsController?
    /// 「提醒管理」窗口（懒创建）
    private var reminderList: ReminderListController?
    /// 提醒（配置存 UserDefaults，30 秒扫一次）
    private let reminderStore = ReminderStore()
    /// 8 杯水：一天按起止时间均分若干次，记今天的进度
    private let waterTracker = WaterTracker()
    private lazy var reminderCenter = ReminderCenter(
        store: reminderStore,
        priceAlertStore: priceAlertStore,
        characterController: floatingCharacterController,
        waterTracker: waterTracker
    )

    /// 微信未读数（面板左右两个徽标用）
    private var unreadCounts = UnreadBadge.Counts()
    private var lastUnreadFetch = Date.distantPast
    private var unreadFailures = 0
    private var accessibilityRestartTimer: Timer?
    private var accessibilityRestartPolicy = AccessibilityRestartPolicy()
    /// 未读不必每秒看一次；而且 `fetch()` 是主线程同步 AX IPC，
    /// 实测均值 1.2ms、最坏 42ms —— 微信卡住时会连带拖住金价刷新和动画
    private static let unreadFetchInterval: TimeInterval = 3
    /// 连续失败这么多次才把徽标显示成「读不到」，免得一次瞬时失败就闪
    private static let unreadFailureTolerance = 3
    /// 菜单里每类提醒最多列几条，超出的去「管理提醒…」窗口看
    private static let menuListLimit = 5
    /// 法定节假日（"2026-10-01" → "国庆节"），每天刷新一次，落在本地
    private var holidays: [String: String] = [:]
    /// 调休补班日（这些周六/周日要上班，提醒照常）
    private var makeupWorkdays: Set<String> = []
    private var holidayFetchDate: Date?

    /// 价格提醒：金价与股票共用一套（模型与判定见 PriceAlert.swift），存 UserDefaults
    private let priceAlertStore = PriceAlertStore()
    /// 各标的最近的报价，用来算「N 分钟内涨跌」。金价用 `goldHistoryKey`
    private var priceHistory = PriceHistory()
    private static let goldHistoryKey = "__gold__"
    /// 采样间隔：1 秒一刷也没必要每秒都存，5 秒一个点足够算涨跌幅
    private static let priceSampleInterval: TimeInterval = 5
    private var isMenuOpen = false
    private var isFloatingCharacterVisible = true
    private var floatingCharacterSize: FloatingCharacterSizeOption = .defaultOption
    /// 快捷键：行情面板 / 宠物显隐。nil = 用户清掉了
    private var panelHotKey: KeyCombo? = KeyCombo.defaultPanel
    private var characterHotKey: KeyCombo? = KeyCombo.defaultCharacter
    private var meetingHotKey: KeyCombo? = KeyCombo.defaultMeeting
    /// 开会时退出微信（默认开）—— 用户点名要的
    private var meetingQuitsWeChat = true
    /// 切专注模式的两个快捷指令名字，留空 = 不动专注模式
    private var meetingStartShortcut = ""
    private var meetingEndShortcut = ""
    /// 会议模式的外部副作用（退微信、切专注），可注入便于测试
    private let meetingEffects = MeetingSideEffects()
    /// 开机自启动
    private let launchAtLogin = LaunchAtLogin()
    private let hotKeyCenter = HotKeyCenter()
    private var isHoverPanelPinned = false
    /// 问 AI 时把持仓（股数/成本/浮动盈亏）也放进快照。**默认关** ——
    /// 这是本机数据，发不发由用户决定
    private var snapshotIncludesHoldings = false
    /// 拖到屏幕边缘时直接收起（默认关，需要时在菜单「浮动窗口」里打开）
    private var hidesFloatingCharacterAtEdge = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = goldHistoryRecorder
        loadSettings()
        aiSignController.onChange = { [weak self] in
            self?.updateFloatingCharacter()
            self?.rebuildMenu()
        }
        // 下载状态变了要把菜单标题从「检查更新…」换成「正在下载更新…」
        appUpdate.onChange = { [weak self] in
            self?.rebuildMenu()
        }
        menu.delegate = self
        statusItem.menu = menu
        updateStatusTitle()
        rebuildMenu()
        restartTimer()
        startAccessibilityRestartMonitoring()
        setupHoverTracking()
        floatingCharacterController.setSize(floatingCharacterSize)
        floatingCharacterController.update(
            price: format(price: currentPrice),
            numericPrice: currentPrice,
            isNegative: currentPriceInfo.isNegative
        )
        floatingCharacterController.setVisible(effectiveCharacterVisible)
        reminderCenter.start()
        // 头顶牌子只有一个位置：倒计时优先（它有时效性），不在跑时显示喝水的进度
        reminderCenter.secondaryPlaqueText = { [weak self] in self?.waterTracker.plaqueText }
        // 带着会议模式重启时也要装上，否则提醒会照弹
        applyMeetingSuppression()
        askLaunchAtLoginIfNeeded()
        floatingCharacterController.onReminderClick = { [weak self] in
            self?.reminderCenter.acknowledge() ?? false
        }
        floatingCharacterController.onRightClick = { [weak self] anchor in
            self?.showCharacterMenu(anchor: anchor)
        }
        floatingCharacterController.hidesAtEdge = hidesFloatingCharacterAtEdge
        floatingCharacterController.onAutoHidden = { [weak self] in
            guard let self else { return }
            self.isFloatingCharacterVisible = false
            // 人都藏起来了，聊天窗也别留着（和菜单里的「显示人物」一个处理）
            self.chatController?.close()
            self.saveSettings()
            self.rebuildMenu()
        }
        panelHotKey = loadHotKey(forKey: SettingsKey.panelHotKey, fallback: KeyCombo.defaultPanel)
        characterHotKey = loadHotKey(forKey: SettingsKey.characterHotKey, fallback: KeyCombo.defaultCharacter)
        meetingHotKey = loadHotKey(forKey: SettingsKey.meetingHotKey, fallback: KeyCombo.defaultMeeting)
        applyHotKeys()
        refreshHolidaysIfNeeded()
        // 本地验证用：`MarketBar --test-water-warning` 启动后直接触发一次全屏警告
        if CommandLine.arguments.contains("--test-water-warning") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                self?.testWaterWarning()
            }
        }
        Task {
            await self.refreshPrice()
        }
    }

    // MARK: - 右键人物弹出的菜单

    /// 右键**头部**弹出的快捷菜单。
    ///
    /// 原来右键直接开聊天窗 —— 但右键是「随手在人物身上做一件事」的手势，
    /// 只能干一件事太浪费，而且聊天只是其中一种。
    private func showCharacterMenu(anchor: NSRect) {
        let menu = NSMenu()
        // ⚠️ 必须关掉自动校验：默认 autoenablesItems 会按「target 能不能响应这个
        // selector」把 isEnabled 重置回 true，我下面手动置灰的那几项会被它顶回来
        menu.autoenablesItems = false

        let chat = NSMenuItem(title: "AI 聊天", action: #selector(openChatFromCharacter), keyEquivalent: "")
        chat.target = self
        chat.image = Self.menuSymbol("bubble.left.and.bubble.right")
        menu.addItem(chat)

        // 喝了一杯：水功能没开就置灰，并把原因写在标题里（光灰着不说为什么更让人困惑）
        let water = NSMenuItem(
            title: waterTracker.isEnabled
                ? "喝了一杯（今天 \(waterTracker.menuStatusText)）"
                : "8 杯水未开启",
            action: #selector(recordWaterCup),
            keyEquivalent: ""
        )
        water.target = self
        water.image = Self.menuSymbol("drop.fill")
        water.isEnabled = waterTracker.isEnabled
        menu.addItem(water)

        menu.addItem(NSMenuItem.separator())

        let meeting = NSMenuItem(
            title: meetingMode.isOn ? "关闭会议模式" : "开启会议模式",
            action: #selector(toggleMeetingMode),
            keyEquivalent: ""
        )
        meeting.target = self
        meeting.image = Self.menuSymbol("bell.slash")
        menu.addItem(meeting)

        // 会议模式中人物是被强制藏起来的（也正因为藏起来了，这个菜单根本弹不出来），
        // 所以这一项在会议模式里没有意义 —— 置灰并说明
        let visibility = NSMenuItem(
            title: meetingMode.isOn
                ? "显示人物（会议模式中）"
                : (isFloatingCharacterVisible ? "隐藏人物" : "显示人物"),
            action: #selector(toggleFloatingCharacter),
            keyEquivalent: ""
        )
        visibility.target = self
        visibility.image = Self.menuSymbol(isFloatingCharacterVisible ? "eye.slash" : "eye")
        visibility.isEnabled = !meetingMode.isOn
        menu.addItem(visibility)

        // view 传 nil：location 就是屏幕坐标。锚点取人物顶部中间，菜单从脑袋上方弹出
        menu.popUp(positioning: nil, at: NSPoint(x: anchor.midX, y: anchor.maxY), in: nil)
    }

    /// 菜单图标。取不到就返回 nil（那一项就没有图标，不至于变形）——
    /// 本仓库以前没用过 SF Symbols，这是第一处
    private static func menuSymbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    @objc private func openChatFromCharacter() {
        showChat(anchor: floatingCharacterController.anchorFrame)
    }

    /// 右键人物 → 打开/收起聊天窗（懒创建，和 hoverPanel 一个套路）
    private func showChat(anchor: NSRect) {
        let controller = chatController ?? ClaudeChatController()
        chatController = controller
        controller.toggle(anchor: anchor)
    }

    /// 快照要不要带持仓。默认关：这是本机数据（股数、成本、盈亏），
    /// 打开之后问 AI 时会一并发给 claude
    @objc private func toggleSnapshotHoldings() {
        snapshotIncludesHoldings.toggle()
        rebuildMenu()
        saveSettings()
    }

    @objc private func askAIAboutMarket() {
        let controller = chatController ?? ClaudeChatController()
        chatController = controller
        let quotes = StockWatchlist.entries.map { entry in
            currentStockQuotes[entry.code] ?? .placeholder(code: entry.code, name: entry.name)
        }
        controller.showDraft(
            MarketSnapshotPrompt.make(
                goldPrice: currentPrice,
                quotes: quotes,
                fetchedAt: lastUpdateTime,
                includesHoldings: snapshotIncludesHoldings
            ),
            anchor: floatingCharacterController.anchorFrame
        )
    }

    /// 退出前必须取消在途请求：否则 claude 子进程被 launchd 收养，会继续烧钱
    func applicationWillTerminate(_ notification: Notification) {
        goldTrendController?.close()
        stockKlineController?.close()
        goldHistoryRecorder.stop()
        hotKeyCenter.stop()
        accessibilityRestartTimer?.invalidate()
        chatController?.shutdown()
        aiSignController.shutdown()
        appUpdate.shutdown()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        isHoverPanelPinned = false
        hoverPanel?.dismiss()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval.rawValue, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.refreshPrice()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func refreshPrice() async {
        guard let generation = quoteRefreshGate.begin() else { return }
        let provider = selectedProvider
        defer {
            if quoteRefreshGate.finish(generation) {
                Task { [weak self] in await self?.refreshPrice() }
            }
        }

        // 三个请求并发发起：各自 5 秒超时，串行的话最坏要 15 秒，
        // 而刷新门控会跳过这段时间里的重复请求。
        async let priceTask = service.fetchPriceInfo(for: provider)
        async let marketTask = service.fetchMarketData(currentGoldPrice: currentPrice)
        // 在主线程上取快照：后台那条任务绝不能直接读 StockWatchlist 的全局状态
        let watchlistCodes = StockWatchlist.codes
        let watchlistEntries = StockWatchlist.entries
        async let stockTask = service.fetchStockQuotes(codes: watchlistCodes, fallback: watchlistEntries)

        let info = await priceTask
        let market = await marketTask
        let stocks = await stockTask
        guard quoteRefreshGate.accepts(generation) else { return }
        currentPriceInfo = info
        currentPrice = info.price
        let recordedAt = Date()
        goldHistoryRecorder.recordCurrent(provider, price: info.price, at: recordedAt)
        goldHistoryRecorder.sampleOther(than: provider, at: recordedAt)
        currentMarketData = market
        currentStockQuotes = stocks
        if let code = stockKlineController?.code, let quote = stocks[code] {
            stockKlineController?.updateQuote(quote)
        }
        lastUpdateTime = Date()
        updateStatusTitle()
        refreshHolidaysIfNeeded()
        refreshUnreadIfNeeded()
        // 只起 Task 不 await：它 24 小时才真发一次请求，但绝不能占住刷新槽
        appUpdate.checkForUpdatesIfNeeded()
        updateFloatingCharacter()

        // 先把这一轮的价格记进历史，再判定 —— 判定要用「N 分钟前」的点
        recordPriceSamples()

        // 金价和股票行情都拿到之后再判一次。单一判定点，代价是金价提醒要等到
        // 三个请求里最慢那个回来（各自 5 秒超时）—— 对价格提醒来说无所谓
        checkPriceAlerts()
        // 纯计算，无 await —— 和价格提醒同一个理由挂在这儿
        checkWaterReminders()
        // 纯计算，无 await：不影响金价与状态栏的关键路径
        floatingCharacterController.updateProfitLoss(
            marketClosedGreeting()?.greeting ?? totalProfitLossText()
        )
        scheduleDailyBarsLoadIfNeeded()
        if hoverPanel?.isVisible == true {
            updateHoverPanelContent()
        }
    }

    /// 昨日成交量在一个交易日内是常量，所以每个「行情会话日」只拉一次日线。
    ///
    /// 这里只起 Task 不 await：`refreshPrice` 全程占用刷新请求槽，
    /// 一旦 await 就会把 1 秒一跳卡住（最坏 5 秒），那段时间的价格刷新会被全部丢掉。
    private func scheduleDailyBarsLoadIfNeeded() {
        let key = currentStockQuotes.values.map(\.sessionDate).max() ?? ""
        guard !key.isEmpty else { return }

        // 换会话日（下一个交易日）时整批重来
        if key != dailyBarsSessionKey {
            dailyBars = [:]
            dailyBarsSessionKey = key
        }

        // 只补还缺的：并发请求偶尔会丢一两个，整批判定「成功」会让缺的那几只一整天都是 "--"
        let missing = StockWatchlist.codes.filter { dailyBars[$0] == nil }
        guard !missing.isEmpty, !isLoadingDailyBars, Date() >= nextDailyBarsRetry else { return }

        isLoadingDailyBars = true
        Task { [weak self] in
            guard let self else { return }
            let fetched = await self.service.fetchDailyBars(codes: missing)
            self.isLoadingDailyBars = false

            // 拉取期间可能已经跨了会话日，那一批数据就作废，等下一轮按新键重来
            guard key == self.dailyBarsSessionKey else { return }
            self.dailyBars.merge(fetched) { _, new in new }

            // 退避是为了避免条件的每秒检查变成重试风暴；只缺少数几只时不用等太久
            if fetched.count < missing.count {
                self.nextDailyBarsRetry = Date().addingTimeInterval(fetched.isEmpty ? 60 : 15)
            } else {
                self.nextDailyBarsRetry = .distantPast
            }

            if self.hoverPanel?.isVisible == true {
                self.updateHoverPanelContent()
            }
        }
    }

    /// 微信未读：降频到 3 秒一次，并且读失败时先沿用上一次的显示
    private func refreshUnreadIfNeeded() {
        guard Date().timeIntervalSince(lastUnreadFetch) >= Self.unreadFetchInterval else { return }
        lastUnreadFetch = Date()

        let fetched = UnreadBadge.fetch()
        unreadFailures = fetched.isUnavailable ? unreadFailures + 1 : 0

        let displayed = UnreadBadge.displayed(
            fetched,
            previous: unreadCounts,
            failures: unreadFailures,
            tolerance: Self.unreadFailureTolerance
        )
        unreadCounts = displayed
        floatingCharacterController.updateUnread(main: displayed.weChat, second: displayed.weChatSecond)
    }

    private func startAccessibilityRestartMonitoring() {
        _ = accessibilityRestartPolicy.shouldRestart(
            trusted: UnreadBadge.isAccessibilityAuthorized(), canRestart: false
        )
        let timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkAccessibilityRestart() }
        }
        RunLoop.main.add(timer, forMode: .common)
        accessibilityRestartTimer = timer
    }

    private func checkAccessibilityRestart() {
        let canRestart = !isMenuOpen
            && NSApp.modalWindow == nil
            && chatController?.isVisible != true
            && watchlistSettings?.isVisible != true
            && reminderList?.isVisible != true
            && goldTrendController?.isVisible != true
            && stockKlineController?.isVisible != true
        guard accessibilityRestartPolicy.shouldRestart(
            trusted: UnreadBadge.isAccessibilityAuthorized(), canRestart: canRestart
        ) else { return }

        accessibilityRestartTimer?.invalidate()
        accessibilityRestartTimer = nil
        AccessibilityRestart.relaunch { message in
            NSLog("MarketBar: automatic restart after accessibility authorization failed: %@", message)
            let alert = NSAlert()
            alert.messageText = "辅助功能已授权，但自动重启失败"
            alert.informativeText = "\(message)\n请退出 MarketBar 后重新打开，授权才能可靠生效。"
            alert.addButton(withTitle: "知道了")
            alert.runModal()
        }
    }

    private func updateStatusTitle() {
        guard let button = statusItem.button else { return }

        // 状态栏平时只显示价格，例如 "1049.59"
        //
        // 会议模式下不显示价格，但**必须留点东西**：statusItem 是 variableLength，
        // 标题为空会缩到几乎点不到，人就找不回来关不掉了（热键成了唯一退路）。
        // 用一个一眼看得出「不是价格」的占位，顺带也就知道自己还在会议模式里
        let attributed = NSAttributedString(
            string: meetingMode.isOn ? "——" : format(price: currentPrice),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ]
        )

        button.image = nil
        button.imagePosition = .noImage
        button.attributedTitle = attributed
        button.toolTip = meetingMode.isOn ? "会议模式：提醒已静音，价格不显示" : nil
    }

    /// 人物最终该不该显示 = 用户自己的偏好 且 不在会议模式。
    ///
    /// ⚠️ 绝不能拿 `toggleFloatingCharacter()` 去实现会议模式：它会**翻转并落盘**
    /// `isFloatingCharacterVisible`，等于把用户的真实偏好改掉。
    /// `setVisible(false)` 不动 presentationMode / 面板位置 / 尺寸，
    /// 所以恢复时能原样回到「停在哪个屏幕边缘、多大」
    private var effectiveCharacterVisible: Bool {
        isFloatingCharacterVisible && !meetingMode.isOn
    }

    private func format(price: Double) -> String {
        String(format: "%.2f", price)
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        for provider in GoldProvider.allCases {
            let item = NSMenuItem(
                title: provider.displayName,
                action: #selector(selectProvider(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = provider
            item.isEnabled = provider != selectedProvider
            menu.addItem(item)
        }

        let refreshMenuItem = NSMenuItem(title: "设置刷新频率", action: nil, keyEquivalent: "")
        let refreshSubmenu = NSMenu(title: "设置刷新频率")
        for option in RefreshIntervalOption.allCases {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(selectRefreshInterval(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = option
            item.state = option == refreshInterval ? .on : .off
            refreshSubmenu.addItem(item)
        }
        menu.setSubmenu(refreshSubmenu, for: refreshMenuItem)
        menu.addItem(refreshMenuItem)

        let trendItem = NSMenuItem(title: "金价走势…", action: #selector(showGoldTrend), keyEquivalent: "")
        trendItem.target = self
        menu.addItem(trendItem)
        let historyItem = NSMenuItem(title: "金价记录状态…", action: #selector(showGoldHistoryStatus), keyEquivalent: "")
        historyItem.target = self
        menu.addItem(historyItem)

        menu.addItem(.separator())

        let floatingWindowItem = NSMenuItem(title: "浮动窗口", action: nil, keyEquivalent: "")
        let floatingWindowSubmenu = NSMenu(title: "浮动窗口")

        let visibilityItem = NSMenuItem(
            title: "显示人物",
            action: #selector(toggleFloatingCharacter),
            keyEquivalent: ""
        )
        visibilityItem.target = self
        visibilityItem.state = effectiveCharacterVisible ? .on : .off
        floatingWindowSubmenu.addItem(visibilityItem)

        let hideAtEdgeItem = NSMenuItem(
            title: "拖到边缘自动隐藏",
            action: #selector(toggleHideAtEdge),
            keyEquivalent: ""
        )
        hideAtEdgeItem.target = self
        hideAtEdgeItem.state = hidesFloatingCharacterAtEdge ? .on : .off
        floatingWindowSubmenu.addItem(hideAtEdgeItem)

        let sizeItem = NSMenuItem(title: "调整大小", action: nil, keyEquivalent: "")
        let sizeSubmenu = NSMenu(title: "调整大小")
        for option in FloatingCharacterSizeOption.allCases {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(selectFloatingCharacterSize(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = option
            item.state = option == floatingCharacterSize ? .on : .off
            sizeSubmenu.addItem(item)
        }
        floatingWindowSubmenu.setSubmenu(sizeSubmenu, for: sizeItem)
        floatingWindowSubmenu.addItem(sizeItem)

        menu.setSubmenu(floatingWindowSubmenu, for: floatingWindowItem)
        menu.addItem(floatingWindowItem)

        menu.addItem(.separator())

        menu.addItem(makeWatchlistMenuItem())
        menu.addItem(makeReminderMenuItem())
        menu.addItem(makeWaterMenuItem())
        let hotKeyItem = NSMenuItem(title: "快捷键…", action: #selector(showHotKeySettings), keyEquivalent: "")
        hotKeyItem.target = self
        menu.addItem(hotKeyItem)

        let aiItem = NSMenuItem(title: "问 AI：当前行情…", action: #selector(askAIAboutMarket), keyEquivalent: "")
        aiItem.target = self
        menu.addItem(aiItem)

        let signItem = NSMenuItem(title: "AI 举牌", action: nil, keyEquivalent: "")
        let signMenu = NSMenu(title: "AI 举牌")
        let signStatus = NSMenuItem(title: aiSignController.status, action: nil, keyEquivalent: "")
        signStatus.isEnabled = false
        signMenu.addItem(signStatus)
        for (title, action) in [
            ("设置 DeepSeek / 搜索…", #selector(showAISignSettings)),
            ("立即刷新内容", #selector(refreshAISign)),
            ("查看内容与来源…", #selector(showAISignDetails)),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            signMenu.addItem(item)
        }
        signItem.submenu = signMenu
        menu.addItem(signItem)

        // 紧挨着「问 AI」放：它是那件事的一个开关
        let holdingsToggle = NSMenuItem(
            title: "问 AI 时带上持仓",
            action: #selector(toggleSnapshotHoldings),
            keyEquivalent: ""
        )
        holdingsToggle.target = self
        holdingsToggle.state = snapshotIncludesHoldings ? .on : .off
        menu.addItem(holdingsToggle)
        menu.addItem(NSMenuItem.separator())
        // 自己单独一组：它同时管人物 / 提醒 / 悬停面板 / 状态栏四处，
        // 塞进「浮动窗口」子菜单会让人以为只管人物
        let meetingItem = NSMenuItem(
            title: meetingMode.isOn ? "会议模式：开" : "会议模式：关",
            action: #selector(toggleMeetingMode),
            keyEquivalent: ""
        )
        meetingItem.target = self
        meetingItem.state = meetingMode.isOn ? .on : .off
        menu.addItem(meetingItem)

        let meetingSettingsItem = NSMenuItem(
            title: "会议模式设置…",
            action: #selector(showMeetingSettings),
            keyEquivalent: ""
        )
        meetingSettingsItem.target = self
        menu.addItem(meetingSettingsItem)

        menu.addItem(NSMenuItem.separator())
        // macOS 的惯例：「检查更新」紧挨在「关于」上面
        let checkUpdateItem = NSMenuItem(
            title: appUpdate.menuTitle,
            action: #selector(checkForUpdates),
            keyEquivalent: ""
        )
        checkUpdateItem.target = self
        // 下载中不让再点，免得同时起两个下载
        checkUpdateItem.isEnabled = !appUpdate.isDownloading
        menu.addItem(checkUpdateItem)

        // 紧挨着「检查更新」放：它是那件事的一个开关（写法同「问 AI 时带上持仓」）
        let autoUpdateItem = NSMenuItem(
            title: "自动检查更新",
            action: #selector(toggleAutoUpdateCheck),
            keyEquivalent: ""
        )
        autoUpdateItem.target = self
        autoUpdateItem.state = appUpdate.autoCheckEnabled ? .on : .off
        menu.addItem(autoUpdateItem)

        let launchAtLoginItem = NSMenuItem(
            title: "开机自动启动",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        launchAtLoginItem.state = launchAtLogin.isOn ? .on : .off
        menu.addItem(launchAtLoginItem)

        menu.addItem(NSMenuItem.separator())
        let aboutItem = NSMenuItem(title: "关于 MarketBar…", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        let quitItem = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc
    private func selectProvider(_ sender: NSMenuItem) {
        guard let provider = sender.representedObject as? GoldProvider else { return }
        guard provider != selectedProvider else { return }
        quoteRefreshGate.invalidate()
        priceHistory.remove(key: Self.goldHistoryKey)
        selectedProvider = provider
        currentPrice = 0
        currentPriceInfo = .empty
        currentMarketData = .empty
        lastUpdateTime = nil
        updateStatusTitle()
        floatingCharacterController.resetQuoteHistory()
        floatingCharacterController.update(
            price: format(price: currentPrice),
            numericPrice: currentPrice,
            isNegative: nil
        )
        rebuildMenu()
        saveSettings()
        Task {
            await self.refreshPrice()
        }
    }

    @objc private func showGoldHistoryStatus() {
        Task { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = "金价历史记录"
            do {
                let summaries = try await goldHistoryRecorder.summaries()
                let formatter = DateFormatter()
                formatter.dateStyle = .short
                formatter.timeStyle = .short
                let lines = summaries.map { item in
                    let span = item.first.flatMap { first in
                        item.last.map { "（\(formatter.string(from: first)) 至 \(formatter.string(from: $0))）" }
                    } ?? "（等待首次有效报价）"
                    return "\(item.provider.displayName)：\(item.count) 条 \(span)"
                }

                alert.informativeText = (
                    ["每家银行每分钟最多保存一条，仅记录程序运行时取到的有效价格。"]
                    + lines
                    + ["保存于：\(GoldHistoryStore.defaultURL.path)"]
                ).joined(separator: "\n")
            } catch {
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
            }
            alert.addButton(withTitle: "好")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func showGoldTrend() {
        let controller = goldTrendController ?? GoldTrendWindowController { [weak self] provider, start, end in
            guard let self else { throw GoldHistoryError.database("应用已关闭") }
            return try await self.goldHistoryRecorder.trend(provider: provider, from: start, to: end)
        }
        goldTrendController = controller
        controller.show(provider: selectedProvider)
    }

    @objc
    private func selectRefreshInterval(_ sender: NSMenuItem) {
        guard let option = sender.representedObject as? RefreshIntervalOption else { return }
        refreshInterval = option
        rebuildMenu()
        restartTimer()
        saveSettings()
    }

    // MARK: - 自选配置

    private func makeWatchlistMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "自选配置", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "自选配置")

        let edit = NSMenuItem(title: "编辑自选与持仓…", action: #selector(showWatchlistSettings), keyEquivalent: "")
        edit.target = self
        submenu.addItem(edit)

        submenu.addItem(.separator())

        let open = NSMenuItem(title: "打开配置文件…", action: #selector(openWatchlistConfig), keyEquivalent: "")
        open.target = self
        submenu.addItem(open)

        let reload = NSMenuItem(title: "重新载入配置", action: #selector(reloadWatchlistConfig), keyEquivalent: "")
        reload.target = self
        submenu.addItem(reload)

        menu.setSubmenu(submenu, for: item)
        return item
    }

    /// 打开配置窗口（懒创建）。保存后由 `saveWatchlistConfig(_:)` 落盘并重载。
    @objc private func showWatchlistSettings() {
        let controller = watchlistSettings ?? {
            let created = WatchlistSettingsController()
            created.onSave = { [weak self] config in self?.saveWatchlistConfig(config) ?? false }
            return created
        }()
        watchlistSettings = controller
        controller.show()
    }

    /// 配置窗口点「保存」：写盘 + 重载 + 作废缓存里的行情。
    /// 返回是否写成功 —— 失败时窗口不关，用户的改动还留在界面上
    private func saveWatchlistConfig(_ config: WatchlistConfig) -> Bool {
        guard config.write() else {
            let alert = NSAlert()
            alert.messageText = "配置没能保存"
            alert.informativeText = "写不进 \(WatchlistConfig.fileURL.path)\n请检查目录权限或磁盘空间，改动还留在窗口里。"
            alert.addButton(withTitle: "知道了")
            alert.runModal()
            return false
        }
        applyWatchlistConfig()
        return true
    }

    /// 用默认编辑器打开配置文件（不存在会先按默认值生成一份）
    @objc private func openWatchlistConfig() {
        let url = WatchlistConfig.fileURL
        if !FileManager.default.fileExists(atPath: url.path) {
            WatchlistConfig.load().write(to: url)
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func reloadWatchlistConfig() {
        applyWatchlistConfig()
    }

    /// 重新从配置文件读清单与持仓。
    ///
    /// 行情缓存必须一起清掉：清单里删掉的代码若留在 `currentStockQuotes` /
    /// `dailyBars` 里，合计盈亏会把它算进去（面板上看不见，但数字是错的）。
    private func applyWatchlistConfig() {
        quoteRefreshGate.invalidate()
        StockWatchlist.reload()
        StockHoldings.reload()
        currentStockQuotes = [:]
        priceHistory.retain(keys: [Self.goldHistoryKey])
        dailyBars = [:]
        dailyBarsSessionKey = ""
        if hoverPanel?.isVisible == true { updateHoverPanelContent() }
    }

    // MARK: - 提醒

    private func makeReminderMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "提醒", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "提醒")

        // 菜单里只列前几条，多了就去「管理提醒…」里看 —— 免得下拉拉老长。
        // 两类**合起来**算上限：各自 prefix 的话能列出十条，而「还有 N 条」按总数>5 判，
        // 两边对不上（列表比上限长，却不显示还有多少条）
        var combined: [NSMenuItem] = reminderStore.reminders.map { reminder in
            let item = NSMenuItem(
                title: menuTitle(for: reminder),
                action: #selector(editReminder(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = reminder
            return item
        }
        combined += priceAlertStore.alerts.map { alert in
            let item = NSMenuItem(
                title: "\(alert.summary(displayName: displayName(for: alert.target))) · \(alert.methods.title)",
                action: #selector(editPriceAlert(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = alert
            return item
        }

        for item in combined.prefix(Self.menuListLimit) { submenu.addItem(item) }
        if combined.count > Self.menuListLimit {
            let more = NSMenuItem(
                title: "还有 \(combined.count - Self.menuListLimit) 条…",
                action: #selector(showReminderList),
                keyEquivalent: ""
            )
            more.target = self
            submenu.addItem(more)
        }
        if !combined.isEmpty { submenu.addItem(.separator()) }

        // 定时和倒计时合一个入口 —— 表单里有「定时 / 倒计时」的分段控件可以当场切，
        // 菜单再分两个是重复的。价格是另一张表，单独给一个入口
        submenu.addItem(makeAddItem(title: "添加提醒…", action: #selector(addReminder)))
        submenu.addItem(makeAddItem(title: "添加价格提醒…", action: #selector(addPriceAlert)))

        let manage = NSMenuItem(title: "管理提醒…", action: #selector(showReminderList), keyEquivalent: "")
        manage.target = self
        submenu.addItem(manage)

        let waitItem = NSMenuItem(title: "提示后多久弹窗", action: nil, keyEquivalent: "")
        let waitSubmenu = NSMenu(title: "提示后多久弹窗")
        for option in ReminderAcknowledgeOption.allCases {
            let entry = NSMenuItem(
                title: option.title,
                action: #selector(selectReminderAcknowledge(_:)),
                keyEquivalent: ""
            )
            entry.target = self
            entry.representedObject = option
            entry.state = option == reminderAcknowledge ? .on : .off
            waitSubmenu.addItem(entry)
        }
        menu.setSubmenu(waitSubmenu, for: waitItem)
        submenu.addItem(waitItem)

        let test = NSMenuItem(title: "测试：立即提醒", action: #selector(testReminder), keyEquivalent: "")
        test.target = self
        submenu.addItem(test)

        if !reminderStore.reminders.isEmpty {
            let clear = NSMenuItem(title: "清空全部", action: #selector(clearReminders), keyEquivalent: "")
            clear.target = self
            submenu.addItem(clear)
        }

        menu.setSubmenu(submenu, for: item)
        return item
    }

    /// 菜单里那一行。正在跑的倒计时把剩余时间顶在最前面，一拉开菜单就知道还剩多久
    /// （菜单每次打开都会重建，所以这个数字是新鲜的）
    private func menuTitle(for reminder: Reminder) -> String {
        guard let remaining = ReminderScheduler.remainingText(reminder, at: Date()) else {
            return reminder.summary
        }
        return "\(remaining)  \(reminder.summary)"
    }

    /// 气泡到弹窗的等待时间：只影响「两个提醒方式都勾」的那条路
    @objc private func selectReminderAcknowledge(_ sender: NSMenuItem) {
        guard let option = sender.representedObject as? ReminderAcknowledgeOption else { return }
        reminderAcknowledge = option
        reminderCenter.acknowledgeWindow = option.rawValue
        rebuildMenu()
        saveSettings()
    }

    /// 「提醒管理」窗口：定时提醒、倒计时、价格提醒都在一张表里
    @objc private func showReminderList() {
        let controller = reminderList ?? {
            let created = ReminderListController()
            created.displayName = { [weak self] target in self?.displayName(for: target) ?? "" }
            created.onAddReminder = { [weak self] in self?.addReminder() }
            created.onAddPriceAlert = { [weak self] in self?.showPriceAlertDialog(editing: nil) }
            created.onEdit = { [weak self] entry in
                switch entry {
                case .reminder(let reminder): self?.showReminderDialog(editing: reminder)
                case .priceAlert(let alert): self?.showPriceAlertDialog(editing: alert)
                }
            }
            created.onDelete = { [weak self] entries in self?.deleteReminderEntries(entries) }
            created.onTest = { [weak self] in
                guard let self else { return }
                let sample = self.reminderStore.reminders.first
                    ?? Reminder(title: "测试提醒", body: "这是一条测试提醒", hour: 9, minute: 0)
                self.reminderCenter.presenter.fire(
                    title: sample.title,
                    body: sample.body,
                    methods: sample.methods,
                    key: UUID()
                )
            }
            return created
        }()
        reminderList = controller
        controller.show(reminders: reminderStore.reminders, priceAlerts: priceAlertStore.alerts)
    }

    /// 删除不可逆，删之前先问一句
    private func confirmDeletion(_ message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "确认删除？"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func deleteReminderEntries(_ entries: [ReminderListEntry]) {
        guard !entries.isEmpty else { return }
        guard confirmDeletion("将删除选中的 \(entries.count) 条提醒，删除后无法恢复。") else { return }

        for entry in entries {
            switch entry {
            case .reminder(let reminder): reminderStore.remove(id: reminder.id)
            case .priceAlert(let alert): priceAlertStore.remove(id: alert.id)
            }
        }
        reminderCenter.reload()
        rebuildMenu()
        refreshReminderListIfVisible()
    }

    /// 增删改之后就地刷新管理窗口（没开着就什么都不做）
    private func refreshReminderListIfVisible() {
        reminderList?.refresh(reminders: reminderStore.reminders, priceAlerts: priceAlertStore.alerts)
    }

    private func makeAddItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - 8 杯水

    private func makeWaterMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "8 杯水", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "8 杯水")

        // 状态行：不能点的信息行（同「AI 举牌」的状态行写法）
        let status = NSMenuItem(title: "今天 \(waterTracker.menuStatusText)", action: nil, keyEquivalent: "")
        status.isEnabled = false
        submenu.addItem(status)

        if waterTracker.isEnabled {
            submenu.addItem(makeAddItem(title: "喝了一杯（+1）", action: #selector(recordWaterCup)))
        }
        submenu.addItem(NSMenuItem.separator())

        let toggle = NSMenuItem(title: "开启", action: #selector(toggleWaterTracking), keyEquivalent: "")
        toggle.target = self
        toggle.state = waterTracker.isEnabled ? .on : .off
        submenu.addItem(toggle)
        submenu.addItem(makeAddItem(title: "设置…", action: #selector(showWaterSettings)))
        submenu.addItem(makeAddItem(title: "测试：全屏警告", action: #selector(testWaterWarning)))

        menu.setSubmenu(submenu, for: item)
        return item
    }

    /// 到点就提醒。走的是和提醒同一条呈现路径（`AlertPresenter`），
    /// 所以**会议模式的抑制与补放自动生效**，不用另写一套
    private func checkWaterReminders() {
        // 跨天先归零：app 一直开着跨零点也要正确重置
        if waterTracker.resetIfNewDay() {
            reminderCenter.refreshPlaque()
            rebuildMenu()
        }
        guard let cup = waterTracker.dueCup() else { return }

        // 先登记再响：和价格提醒一个道理，避免模态框阻塞期间把同一杯重复触发
        waterTracker.markFired(cup)
        let drunk = waterTracker.progress.drunk
        let cups = waterTracker.plan.effectiveCups
        reminderCenter.presenter.fire(
            title: "该喝水了",
            body: WaterSchedule.alertBody(cup: cup, drunk: drunk, cups: cups),
            methods: waterTracker.plan.methods,
            key: waterTracker.alertKey
        )
    }

    /// 菜单里的本地测试：不用等到点，直接按当前进度预览一次全屏警告
    @objc private func testWaterWarning() {
        let drunk = waterTracker.progress.drunk
        let cups = waterTracker.plan.effectiveCups
        reminderCenter.presenter.fire(
            title: "该喝水了",
            body: WaterSchedule.alertBody(cup: min(drunk, max(cups - 1, 0)), drunk: drunk, cups: cups),
            methods: .screenWarning,
            key: waterTracker.alertKey
        )
    }

    @objc private func recordWaterCup() {
        guard waterTracker.record() else { return }
        reminderCenter.refreshPlaque()
        rebuildMenu()
    }

    @objc private func toggleWaterTracking() {
        waterTracker.setEnabled(!waterTracker.isEnabled)
        // 开了才占头顶那个位置，关了要让出来
        reminderCenter.refreshPlaque()
        rebuildMenu()
    }

    @objc private func showWaterSettings() {
        let form = WaterSettingsView(plan: waterTracker.plan)
        let dialog = NSAlert()
        dialog.messageText = "8 杯水"
        dialog.informativeText = "在起止时间之间均分这几杯，到点提醒"
        dialog.addButton(withTitle: "保存")
        dialog.addButton(withTitle: "取消")
        dialog.accessoryView = form
        dialog.window.initialFirstResponder = form.firstResponderControl

        // 和其他设置框一致：模态期间停掉热键，免得又切一次会议模式把自己绕进去
        hotKeyCenter.stop()
        defer { applyHotKeys() }
        guard dialog.runModal() == .alertFirstButtonReturn else { return }

        waterTracker.setPlan(form.plan)
        reminderCenter.refreshPlaque()
        rebuildMenu()
    }

    @objc private func addReminder() {
        showReminderDialog(editing: nil)
    }

    @objc private func editReminder(_ sender: NSMenuItem) {
        guard let reminder = sender.representedObject as? Reminder else { return }
        showReminderDialog(editing: reminder)
    }

    @objc private func testReminder() {
        let sample = reminderStore.reminders.first
            ?? Reminder(title: "测试提醒", body: "这是一条测试提醒", hour: 9, minute: 0)
        reminderCenter.fire(sample)
    }

    /// 拖到边缘自动隐藏的开关：打开后拖到屏幕左右边缘直接收起人物，
    /// 想再见到它走上面的「显示人物」
    @objc private func toggleHideAtEdge() {
        hidesFloatingCharacterAtEdge.toggle()
        floatingCharacterController.hidesAtEdge = hidesFloatingCharacterAtEdge
        rebuildMenu()
        saveSettings()
    }

    /// 「清除全部」现在把两类提醒一起清 —— 菜单是合起来的，清一半会很怪。
    /// 想只清一类就去管理窗口里多选删除
    @objc private func clearReminders() {
        let total = reminderStore.reminders.count + priceAlertStore.alerts.count
        guard total > 0 else { return }
        guard confirmDeletion("将删除全部 \(total) 条提醒（含价格提醒），删除后无法恢复。") else { return }

        reminderStore.removeAll()
        priceAlertStore.removeAll()
        reminderCenter.presenter.cancelAll()
        reminderCenter.reload()
        rebuildMenu()
        refreshReminderListIfVisible()
    }

    /// 添加 / 编辑提醒的对话框：定时（时刻 + 重复）或倒计时（时长 + 循环），
    /// 外加文案与两种提醒方式（宠物提示 / 弹窗）
    private func showReminderDialog(editing reminder: Reminder?) {
        let alert = NSAlert()
        alert.messageText = reminder == nil ? "添加提醒" : "编辑提醒"
        alert.informativeText = reminder == nil
            ? "定时精确到秒；倒计时会跑在人物头顶上，两种提醒方式可以都勾"
            : "改完点保存；也可以删除这条提醒"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        if reminder != nil { alert.addButton(withTitle: "删除") }

        let form = ReminderDialogView(reminder: reminder)
        alert.accessoryView = form
        alert.window.initialFirstResponder = form.firstResponderControl

        let response = alert.runModal()
        if response == .alertThirdButtonReturn, let reminder {
            guard confirmDeletion("将删除「\(reminder.body)」，删除后无法恢复。") else { return }
            reminderStore.remove(id: reminder.id)
            reminderCenter.reload()
            rebuildMenu()
            refreshReminderListIfVisible()
            return
        }
        guard response == .alertFirstButtonReturn else { return }

        guard let edited = form.makeReminder(basedOn: reminder) else {
            NSSound.beep()
            return
        }
        reminderStore.upsert(edited)
        reminderCenter.reload()
        rebuildMenu()
        refreshReminderListIfVisible()
    }

    @objc private func showAbout() {
        AboutMarketBar.show()
    }

    // MARK: - 开机自启动

    @objc private func toggleLaunchAtLogin() {
        let enabling = !launchAtLogin.isOn
        if let message = launchAtLogin.setEnabled(enabling) {
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: "好")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        rebuildMenu()
    }

    /// 首次启动问一次要不要开机自启。
    ///
    /// 延迟几秒再问：先把状态栏、菜单、行情都立起来，别让一个弹窗挡在启动路径上。
    /// 问过就记下（无论选了什么），不再重复打扰
    private func askLaunchAtLoginIfNeeded() {
        let defaults = UserDefaults.standard
        // 记一行：这个状态不透明，出了事只能靠它查（这次排查就是因为没有它）
        NSLog("MarketBar: 开机自启动 state=%@ asked=%@",
              String(describing: LaunchAtLogin.systemState()),
              defaults.bool(forKey: SettingsKey.askedLaunchAtLogin) ? "yes" : "no")
        guard LaunchAtLogin.shouldAskFirstTime(
            asked: defaults.bool(forKey: SettingsKey.askedLaunchAtLogin),
            state: LaunchAtLogin.systemState()
        ) else { return }

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, self.chatController?.isVisible != true else { return }
            defaults.set(true, forKey: SettingsKey.askedLaunchAtLogin)

            let alert = NSAlert()
            alert.messageText = "开机时自动启动 MarketBar？"
            alert.informativeText = "这样重启电脑后它会自己回来。之后可以在菜单里改。"
            alert.addButton(withTitle: "开机自启")
            alert.addButton(withTitle: "不用了")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }

            if let message = self.launchAtLogin.setEnabled(true) {
                let failure = NSAlert()
                failure.messageText = message
                failure.addButton(withTitle: "好")
                failure.runModal()
            }
            self.rebuildMenu()
        }
    }

    // MARK: - 会议模式

    @objc private func toggleMeetingMode() {
        setMeetingMode(!meetingMode.isOn)
    }

    private func setMeetingMode(_ on: Bool) {
        guard on != meetingMode.isOn else { return }
        meetingMode.setOn(on)   // 先落盘
        applyMeetingSuppression()

        if on {
            // 照 menuWillOpen 那套收摊：正在展开的都收起来
            isHoverPanelPinned = false
            hoverPanel?.dismiss()
            // setVisible(false) 会连气泡和倒计时牌一起收掉
            floatingCharacterController.setVisible(false)
            chatController?.close()
            // 补放放到一半又被拉进会议模式：把没放完的还回队列，
            // 既不能丢，也不能等会儿重放一遍
            meetingMode.prepend(reminderCenter.presenter.cancelReplay())

            // 退微信：只退正在跑的，并记下退了哪些 —— 散会后只把**这些**开回来
            if meetingQuitsWeChat {
                // 记「尝试过的」而不是「脚本说成功的」—— 见 quitWeChats 的注释
                let attempted = meetingEffects.quitWeChats()
                meetingMode.quitWeChatBundleIDs = attempted
                verifyWeChatQuit(attempted)
            }
            meetingEffects.applyFocus(shortcut: meetingStartShortcut)
        } else {
            floatingCharacterController.setVisible(effectiveCharacterVisible)

            // 先取出来再清记录，然后开回来
            let toRestore = meetingMode.quitWeChatBundleIDs
            meetingMode.quitWeChatBundleIDs = []
            meetingEffects.restoreWeChats(toRestore)
            verifyWeChatRestored(toRestore)
            meetingEffects.applyFocus(shortcut: meetingEndShortcut)
        }

        updateStatusTitle()
        rebuildMenu()

        // 界面先恢复，最后再补放
        if !on { replayMissedAlerts() }
    }

    /// 「会议模式设置…」：退不退微信、切专注模式用哪两个快捷指令
    @objc private func showMeetingSettings() {
        let form = MeetingSettingsView(
            quitsWeChat: meetingQuitsWeChat,
            startShortcut: meetingStartShortcut,
            endShortcut: meetingEndShortcut
        )
        let dialog = NSAlert()
        dialog.messageText = "会议模式"
        dialog.informativeText = "打开会议模式时做什么、关掉时做什么"
        dialog.addButton(withTitle: "保存")
        dialog.addButton(withTitle: "取消")
        dialog.accessoryView = form
        dialog.window.initialFirstResponder = form.firstResponderControl

        // 和快捷键设置一样：模态框期间把热键停了，免得又切一次会议模式把自己绕进去
        hotKeyCenter.stop()
        defer { applyHotKeys() }
        guard dialog.runModal() == .alertFirstButtonReturn else { return }

        meetingQuitsWeChat = form.quitsWeChat
        meetingStartShortcut = form.startShortcut
        meetingEndShortcut = form.endShortcut
        saveSettings()
        rebuildMenu()
    }

    /// 会议模式的副作用出问题时说一句。
    ///
    /// ⚠️ 两条硬约束，都是共享屏幕场景逼出来的：
    ///   · 文案要**短** —— 字越多，屏幕上越显眼
    ///   · **不能出现具体 app 的名字** —— 「微信」两个字出现在别人屏幕上的
    ///     弹窗里，本身就是信息泄露。是哪个 app 只写进 NSLog
    private func reportMeetingTrouble(title: String, bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        NSLog("MarketBar: %@ —— %@", title, bundleIDs.joined(separator: ", "))
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "检查「自动化」授权"
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// 退出是异步的：发完 quit 要等它真的没了才算数（AppleScript 的返回值不可信）
    private func verifyWeChatQuit(_ bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, self.meetingMode.isOn else { return }
            self.reportMeetingTrouble(
                title: "进入会议模式失败",
                bundleIDs: self.meetingEffects.verifyQuit(bundleIDs)
            )
        }
    }

    /// 开回来同样是异步的，「派发成功」不等于「真的起来了」
    private func verifyWeChatRestored(_ bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard let self, !self.meetingMode.isOn else { return }
            self.reportMeetingTrouble(
                title: "退出会议模式时出错",
                bundleIDs: self.meetingEffects.verifyRestored(bundleIDs)
            )
        }
    }

    /// 「装没装 sink」就是呈现层的抑制开关本身（见 `AlertPresenter.recordIfSuppressed`），
    /// 所以它必须和 `meetingMode.isOn` 严格同步 —— 忘了卸就等于提醒永远被吞掉
    private func applyMeetingSuppression() {
        reminderCenter.presenter.suppressedSink = meetingMode.isOn
            ? { [weak self] alert in self?.meetingMode.enqueue(alert) }
            : nil
    }

    /// 把会议期间攒下的提醒补上。
    ///
    /// 补放期间要把热键停掉：热键是 NSEvent 监视器，而模态框期间主队列还在跑，
    /// 不拦的话补放中途还能再按一次（和 showHotKeySettings 的处理一致）
    private func replayMissedAlerts() {
        // 先取走并落盘空队列：中途崩了只会少放一次，不会重放一遍
        let items = meetingMode.takeAll()
        guard !items.isEmpty else { return }
        hotKeyCenter.stop()
        defer { applyHotKeys() }
        reminderCenter.presenter.replay(items)
    }

    /// 手动检查：不管开关和 24 小时的节流，点了就查
    @objc private func checkForUpdates() {
        appUpdate.checkForUpdates()
    }

    @objc private func toggleAutoUpdateCheck() {
        appUpdate.autoCheckEnabled.toggle()
        rebuildMenu()
    }

    @objc
    private func quit() {
        NSApp.terminate(nil)
    }

    @objc
    private func toggleFloatingCharacter() {
        // 会议模式中菜单里的「显示人物」显示的是「未勾选」（人物确实没显示），
        // 这时候点一下会把它翻转并**持久化** —— 等于用户点了一个看起来是关的勾，
        // 却把自己的真实偏好关掉了。直接不受理
        guard !meetingMode.isOn else { return }
        isFloatingCharacterVisible.toggle()
        floatingCharacterController.setVisible(isFloatingCharacterVisible)
        // 人物都藏起来了，它的聊天窗也别留着
        if !isFloatingCharacterVisible {
            chatController?.close()
        }
        rebuildMenu()
        saveSettings()
    }

    @objc
    private func selectFloatingCharacterSize(_ sender: NSMenuItem) {
        guard let option = sender.representedObject as? FloatingCharacterSizeOption else { return }
        floatingCharacterSize = option
        floatingCharacterController.setSize(option)
        rebuildMenu()
        saveSettings()
    }

    // MARK: - Price Alert

    /// 记一笔报价。窗口按当前配置里最长的那条算，没配就留 5 分钟
    private func recordPriceSamples(now: Date = Date()) {
        let minutes = priceAlertStore.alerts
            .compactMap { alert -> Int? in
                if case .movesWithin(_, let minutes) = alert.direction { return minutes }
                return nil
            }
            .max() ?? 5
        let window = TimeInterval(min(minutes, 120) * 60)

        for (code, quote) in currentStockQuotes {
            guard let price = quote.numericPrice,
                  QuoteFreshness.evaluate(quote, at: now, holidays: holidays) == .current else { continue }
            priceHistory.record(price: price, for: code, at: now, window: window,
                                sampleInterval: Self.priceSampleInterval)
        }
        if currentPrice > 0 {
            priceHistory.record(price: currentPrice, for: Self.goldHistoryKey, at: now,
                                window: window, sampleInterval: Self.priceSampleInterval)
        }
    }

    /// N 分钟前的价格。
    ///
    /// 历史不够长时返回 nil（刚启动、刚加进自选）—— **宁可这轮不判**，
    /// 也别拿一个更近的价格冒充「N 分钟前」，那会算出偏小的涨跌幅、静默漏报
    private func referencePrice(for target: PriceAlert.Target, minutes: Int, now: Date) -> Double? {
        let key = target.code ?? Self.goldHistoryKey
        return priceHistory.referencePrice(for: key, minutes: minutes, at: now)
    }

    private func checkPriceAlerts() {
        guard !priceAlertStore.alerts.isEmpty else { return }
        let now = Date()

        for alert in priceAlertStore.alerts {
            // 这只标的这轮没行情（停牌、接口没返回）就跳过，别拿旧价格去判
            guard let targetPrice = currentPrice(for: alert.target, at: now) else { continue }

            var reference: Double?
            if case .movesWithin(_, let minutes) = alert.direction {
                reference = referencePrice(for: alert.target, minutes: minutes, now: now)
            }
            let outcome = PriceAlertEvaluator.evaluate(alert, price: targetPrice, referencePrice: reference)
            // 闩锁变了就落盘：不落盘的话「不重复」的提醒重启后会再响一次
            if outcome.updated != alert {
                priceAlertStore.upsert(outcome.updated)
            }
            guard outcome.fired else { continue }

            reminderCenter.presenter.fire(
                title: "\(alert.direction.arrow) \(displayName(for: alert.target))",
                body: alert.displayMessage(price: targetPrice),
                methods: alert.methods,
                key: alert.id
            )
        }
    }

    /// 某个标的此刻的价格；没有可用价格就返回 nil
    private func currentPrice(for target: PriceAlert.Target, at now: Date) -> Double? {
        switch target {
        case .gold:
            return currentPrice > 0 ? currentPrice : nil
        case .stock(let code):
            guard let quote = currentStockQuotes[code] else { return nil }
            return PriceAlertEvaluator.currentStockPrice(quote, at: now, holidays: holidays)
        }
    }

    /// 菜单与提醒标题里用的显示名
    private func displayName(for target: PriceAlert.Target) -> String {
        switch target {
        case .gold:
            return "金价"
        case .stock(let code):
            if let quote = currentStockQuotes[code], !quote.name.isEmpty { return quote.name }
            return StockWatchlist.entries.first { $0.code == code }?.name ?? code
        }
    }

    /// 添加 / 编辑价格提醒
    @objc private func addPriceAlert() {
        showPriceAlertDialog(editing: nil)
    }

    @objc private func editPriceAlert(_ sender: NSMenuItem) {
        guard let alert = sender.representedObject as? PriceAlert else { return }
        showPriceAlertDialog(editing: alert)
    }

    private func showPriceAlertDialog(editing alert: PriceAlert?) {
        let form = PriceAlertDialogView(
            alert: alert,
            targets: PriceAlertDialogView.TargetOption.all(entries: StockWatchlist.entries)
        )

        let dialog = NSAlert()
        dialog.messageText = alert == nil ? "添加价格提醒" : "编辑价格提醒"
        dialog.informativeText = alert == nil
            ? "金价和股票都能盯；不填提示语就用「代码: 价格」"
            : "改完点保存；也可以删除这条"
        dialog.addButton(withTitle: "保存")
        dialog.addButton(withTitle: "取消")
        if alert != nil { dialog.addButton(withTitle: "删除") }
        dialog.accessoryView = form
        dialog.window.initialFirstResponder = form.firstResponderControl

        let response = dialog.runModal()
        if response == .alertThirdButtonReturn, let alert {
            let name = alert.message.isEmpty ? alert.summary(displayName: displayName(for: alert.target)) : alert.message
            guard confirmDeletion("将删除「\(name)」，删除后无法恢复。") else { return }
            priceAlertStore.remove(id: alert.id)
            reminderCenter.presenter.cancelAll()
            rebuildMenu()
            refreshReminderListIfVisible()
            return
        }
        guard response == .alertFirstButtonReturn else { return }

        guard let edited = form.makeAlert(basedOn: alert) else {
            NSSound.beep()
            return
        }
        // 改了阈值/方向之后闩锁要归零，否则新条件要等价格先回到内侧才会响
        priceAlertStore.upsert(edited)
        rebuildMenu()
        refreshReminderListIfVisible()
    }

    private enum SettingsKey {
        static let provider = "selectedProvider"
        static let refreshInterval = "refreshInterval"
        static let floatingCharacterVisible = "floatingCharacterVisible"
        static let floatingCharacterSize = "floatingCharacterSize"
        static let reminderAcknowledge = "reminderAcknowledgeWindow"
        static let hidesAtEdge = "floatingCharacterHidesAtEdge"
        static let snapshotHoldings = "snapshotIncludesHoldings"
        static let panelHotKey = "panelHotKey"
        static let characterHotKey = "characterHotKey"
        static let meetingHotKey = "meetingHotKey"
        static let meetingQuitsWeChat = "meetingQuitsWeChat"
        static let meetingStartShortcut = "meetingStartShortcut"
        static let meetingEndShortcut = "meetingEndShortcut"
        static let askedLaunchAtLogin = "askedLaunchAtLogin"
    }

    private func saveSettings() {
        let defaults = UserDefaults.standard
        defaults.set(selectedProvider == .zheShang ? "zheShang" : "minSheng", forKey: SettingsKey.provider)
        defaults.set(refreshInterval.rawValue, forKey: SettingsKey.refreshInterval)
        defaults.set(isFloatingCharacterVisible, forKey: SettingsKey.floatingCharacterVisible)
        defaults.set(floatingCharacterSize.rawValue, forKey: SettingsKey.floatingCharacterSize)
        defaults.set(reminderAcknowledge.rawValue, forKey: SettingsKey.reminderAcknowledge)
        defaults.set(hidesFloatingCharacterAtEdge, forKey: SettingsKey.hidesAtEdge)
        defaults.set(snapshotIncludesHoldings, forKey: SettingsKey.snapshotHoldings)
        saveHotKey(panelHotKey, forKey: SettingsKey.panelHotKey)
        saveHotKey(characterHotKey, forKey: SettingsKey.characterHotKey)
        saveHotKey(meetingHotKey, forKey: SettingsKey.meetingHotKey)
        defaults.set(meetingQuitsWeChat, forKey: SettingsKey.meetingQuitsWeChat)
        defaults.set(meetingStartShortcut, forKey: SettingsKey.meetingStartShortcut)
        defaults.set(meetingEndShortcut, forKey: SettingsKey.meetingEndShortcut)
    }

    private func loadSettings() {
        let defaults = UserDefaults.standard
        if let providerStr = defaults.string(forKey: SettingsKey.provider) {
            selectedProvider = providerStr == "minSheng" ? .minSheng : .zheShang
        }
        hidesFloatingCharacterAtEdge = defaults.bool(forKey: SettingsKey.hidesAtEdge)
        snapshotIncludesHoldings = defaults.bool(forKey: SettingsKey.snapshotHoldings)
        floatingCharacterController.hidesAtEdge = hidesFloatingCharacterAtEdge
        if let acknowledgeValue = defaults.object(forKey: SettingsKey.reminderAcknowledge) as? Double,
           let option = ReminderAcknowledgeOption(rawValue: acknowledgeValue) {
            reminderAcknowledge = option
        }
        reminderCenter.acknowledgeWindow = reminderAcknowledge.rawValue
        if let intervalValue = defaults.object(forKey: SettingsKey.refreshInterval) as? Double,
           let interval = RefreshIntervalOption(rawValue: intervalValue) {
            refreshInterval = interval
        }
        if defaults.object(forKey: SettingsKey.floatingCharacterVisible) != nil {
            isFloatingCharacterVisible = defaults.bool(forKey: SettingsKey.floatingCharacterVisible)
        }
        if defaults.object(forKey: SettingsKey.meetingQuitsWeChat) != nil {
            meetingQuitsWeChat = defaults.bool(forKey: SettingsKey.meetingQuitsWeChat)
        }
        meetingStartShortcut = defaults.string(forKey: SettingsKey.meetingStartShortcut) ?? ""
        meetingEndShortcut = defaults.string(forKey: SettingsKey.meetingEndShortcut) ?? ""
        if let rawSize = defaults.object(forKey: SettingsKey.floatingCharacterSize) as? Double {
            // 老版本存过的 220 / 260 已经不在档位里了，按最接近的档位还原
            floatingCharacterSize = FloatingCharacterSizeOption.option(forPersistedValue: rawSize)
        }
    }

    // MARK: - Hover Panel

    /// 快捷键呼出/收起面板。位置和鼠标悬停时用的是同一个（状态项的 frame）
    @objc private func toggleHoverPanel() {
        guard !meetingMode.isOn else { return }
        if hoverPanel?.isVisible == true {
            isHoverPanelPinned = false
            hoverPanel?.dismiss()
            return
        }
        guard let button = statusItem.button, let window = button.window else { return }
        showHoverPanel(below: window.convertToScreen(button.convert(button.bounds, to: nil)))
        isHoverPanelPinned = true
    }

    /// 把当前配置装到监视器上。配置改了重新调一次即可
    private func applyHotKeys() {
        var bindings: [(combo: KeyCombo, action: () -> Void)] = []
        if let panelHotKey {
            bindings.append((panelHotKey, { [weak self] in self?.toggleHoverPanel() }))
        }
        if let characterHotKey {
            bindings.append((characterHotKey, { [weak self] in self?.toggleFloatingCharacter() }))
        }
        if let meetingHotKey {
            bindings.append((meetingHotKey, { [weak self] in self?.toggleMeetingMode() }))
        }
        hotKeyCenter.bind(bindings)
    }

    /// 「快捷键…」设置
    @objc private func showHotKeySettings() {
        let form = HotKeySettingsView(
            panel: panelHotKey, character: characterHotKey, meeting: meetingHotKey
        )

        let dialog = NSAlert()
        dialog.messageText = "快捷键"
        let normalHint = "三项都可以留空（留空 = 不设快捷键）"
        dialog.informativeText = normalHint
        dialog.addButton(withTitle: "保存")
        dialog.addButton(withTitle: "取消")
        form.onChange = { [weak dialog, weak form] in
            guard let dialog, let form else { return }
            let conflict = HotKeyPreferences.conflicts([
                form.panelCombo, form.characterCombo, form.meetingCombo,
            ])
            dialog.buttons.first?.isEnabled = !conflict
            dialog.informativeText = conflict ? "快捷键不能有重复，请修改其中一项" : normalHint
        }
        form.onChange?()
        dialog.accessoryView = form
        dialog.window.initialFirstResponder = form.firstResponderControl

        hotKeyCenter.stop()
        defer { applyHotKeys() }
        guard dialog.runModal() == .alertFirstButtonReturn else { return }
        panelHotKey = form.panelCombo
        characterHotKey = form.characterCombo
        meetingHotKey = form.meetingCombo
        rebuildMenu()
        saveSettings()
    }

    private func saveHotKey(_ combo: KeyCombo?, forKey key: String) {
        // 存 Optional：解出来是 nil 表示「用户清掉了」，和「压根没设过」要分开
        guard let data = try? JSONEncoder().encode(combo) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func loadHotKey(forKey key: String, fallback: KeyCombo?) -> KeyCombo? {
        HotKeyPreferences.load(from: .standard, key: key, fallback: fallback)
    }

    private func setupHoverTracking() {
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseMove()
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseMove()
            }
            return event
        }
    }

    private func handleMouseMove() {
        guard !isMenuOpen, !meetingMode.isOn,
              let button = statusItem.button,
              let buttonWindow = button.window else { return }

        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let mouseLocation = NSEvent.mouseLocation

        let isOverButton = buttonRect.contains(mouseLocation)

        let isOverPanel = hoverPanel.map {
            $0.isVisible && $0.containsInteraction(mouseLocation, button: buttonRect)
        } ?? false

        if isOverButton && (hoverPanel == nil || !hoverPanel!.isVisible) {
            showHoverPanel(below: buttonRect)
        } else if HoverPanelInteraction.shouldDismiss(
            pinned: isHoverPanelPinned, overButton: isOverButton, overPanel: isOverPanel
        ) {
            hoverPanel?.dismiss()
        } else {
            hoverPanel?.updateHoveredQuote(at: mouseLocation)
        }
    }

    /// 当日盈亏是否显示（交易日 09:00–15:30 之外不显示）
    private var showsTodayProfit: Bool {
        TradingDayDisplay.showsTodayProfit(at: Date(), holidays: holidays)
    }

    private func buildHoverPanelData() -> HoverPanelData {
        let info = currentPriceInfo
        let timeStr: String
        if let time = lastUpdateTime {
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            timeStr = fmt.string(from: time)
        } else {
            timeStr = "--:--:--"
        }

        var alertParts: [String] = []
        for alert in priceAlertStore.alerts(for: .gold) {
            alertParts.append("\(alert.direction.symbol) \(format(price: alert.threshold))")
        }
        let alertInfo = alertParts.isEmpty ? "未设置" : alertParts.joined(separator: " | ")

        // 行算一次，汇总直接用它 —— 两边取同一批数据，不会出现
        // 「列表里有的没算进汇总」这种对不上的情况
        let stockRows = StockWatchlist.entries.map { entry -> StockRow in
            let quote = currentStockQuotes[entry.code]
                ?? .placeholder(code: entry.code, name: entry.name)
            let market = StockMarket.forCode(entry.code) ?? .mainland
            let showProfit = market == .mainland
                ? showsTodayProfit
                : market.showsTodayProfit(at: Date(), quoteDate: quote.sessionDate)
            return StockRow(
                quote: quote,
                volumeRatio: stockVolumeRatio(for: quote),
                showsProfitLoss: showProfit
            )
        }

        return HoverPanelData(
            provider: selectedProvider.displayName,
            price: format(price: currentPrice),
            changeAmount: info.changeAmount,
            changePercent: info.changePercent,
            isNegative: info.isNegative,
            updateTime: timeStr,
            refreshInterval: refreshInterval.title,
            alertInfo: alertInfo,
            market: currentMarketData,
            stocks: stockRows,
            summaries: HoldingSummaryBuilder.summaries(stockRows),
            holidays: holidays
        )
    }

    /// 休市时举牌显示的问候语；交易日返回 nil
    private func marketClosedGreeting() -> (headline: String, greeting: String)? {
        let now = Date()
        guard !MarketCalendar.isTradingDay(now, holidays: holidays) else { return nil }
        if let lines = aiSignController.lines(at: now, isTradingDay: false) { return lines }
        return MarketClosedGreeting.lines(
            for: now,
            holidayName: MarketCalendar.holidayName(on: now, holidays: holidays)
        )
    }

    /// 节假日按天刷新：启动时读本地缓存，每天再拉一次写回本地
    private func refreshHolidaysIfNeeded() {
        let year = MarketCalendar.HolidayCache.year(of: Date())
        if holidays.isEmpty {
            holidays = MarketCalendar.HolidayCache.load(year: year, from: .standard)
        }
        if makeupWorkdays.isEmpty {
            makeupWorkdays = MarketCalendar.HolidayCache.loadMakeupWorkdays(year: year, from: .standard)
        }
        guard holidayFetchDate.map({ !Calendar.current.isDate($0, inSameDayAs: Date()) }) ?? true else { return }
        holidayFetchDate = Date()

        Task { [weak self] in
            guard let self else { return }
            let fetched = await self.service.fetchHolidays(year: year)
            guard !fetched.holidays.isEmpty else { return }   // 拉不到就沿用缓存（可能为空 → 退化为只按周末判断）
            self.holidays = fetched.holidays
            self.makeupWorkdays = fetched.makeupWorkdays
            MarketCalendar.HolidayCache.save(fetched.holidays, year: year, to: .standard)
            MarketCalendar.HolidayCache.saveMakeupWorkdays(fetched.makeupWorkdays, year: year, to: .standard)
        }
    }

    /// 「交易日显示价格与盈亏 / 休市显示问候语」的决策收在这一处
    private func updateFloatingCharacter() {
        aiSignController.refreshIfNeeded(
            canDisplay: effectiveCharacterVisible && !MarketCalendar.isTradingDay(Date(), holidays: holidays)
        )
        if let greeting = marketClosedGreeting() {
            floatingCharacterController.update(
                price: greeting.headline,
                numericPrice: currentPrice,
                isNegative: nil,
                profitLossText: greeting.greeting
            )
        } else {
            floatingCharacterController.update(
                price: format(price: currentPrice),
                numericPrice: currentPrice,
                isNegative: currentPriceInfo.isNegative,
                profitLossText: totalProfitLossText() ?? ""
            )
        }
    }

    @objc private func showAISignSettings() {
        hotKeyCenter.stop()
        defer { applyHotKeys() }
        aiSignController.showSettings()
    }

    @objc private func refreshAISign() {
        if aiSignController.settings.enabled {
            aiSignController.refreshIfNeeded(canDisplay: true, force: true)
        } else {
            showAISignSettings()
        }
    }

    @objc private func showAISignDetails() {
        aiSignController.showDetails()
    }

    /// 组合当日盈亏文本（如 "-8,055"）。没有可统计的持仓时返回 nil，举牌退回单行。
    ///
    /// 按自选清单顺序取行情再求和：顺序稳定，结果可复现。
    private func totalProfitLossText() -> String? {
        // 盘前/收盘后/非交易日不显示盈亏
        guard showsTodayProfit else { return nil }

        var quotesByCode: [String: StockQuote] = [:]
        for code in StockWatchlist.codes {
            quotesByCode[code] = currentStockQuotes[code]
        }
        guard let total = StockProfitLoss.totalToday(quotesByCode: quotesByCode) else { return nil }
        return HoldingFormat.profitLossText(total)
    }

    /// 量能倍数：预估全天量 ÷ 昨日全天量。
    private func stockVolumeRatio(for quote: StockQuote) -> Double? {
        guard !quote.sessionDate.isEmpty else { return nil }

        // 报价时间戳属于今天 ⟹ 今天确实有场次在跑 → 用实时进度折算；
        // 否则报价停留在上一场（周末 / 盘前 / 节假日）→ 进度按 1.0，直接显示那一场的收盘倍数。
        // 这个不对称是刻意的：冻结场景传 1.0，开盘 15 分钟的宽限就不会把上一场的收盘倍数也压掉。
        let market = StockMarket.forCode(quote.code) ?? .mainland
        let progress = quote.sessionDate == market.dateString(for: Date())
            ? market.progress(at: Date())
            : 1.0

        return StockVolume.ratio(
            todayVolume: quote.volume,
            previousVolume: StockVolume.previousVolume(
                from: dailyBars[quote.code] ?? [],
                sessionDate: quote.sessionDate,
                maximumAgeDays: market == .mainland ? nil : 10
            ),
            progress: progress
        )
    }

    private func showHoverPanel(below buttonRect: NSRect) {
        guard !meetingMode.isOn else { return }
        hoverPanel?.dismiss()

        let panel = HoverPanel()
        panel.goldProvider = selectedProvider
        panel.loadGoldTrend = { [weak self] provider, start, end in
            guard let self else { throw GoldHistoryError.database("应用已关闭") }
            return try await self.goldHistoryRecorder.trend(provider: provider, from: start, to: end)
        }
        panel.loadStockTrend = { [stockTrendService] code, range in
            try await stockTrendService.fetch(code: code, range: range)
        }
        panel.onOpenStockKline = { [weak self] quote in self?.showStockKline(quote) }
        panel.show(below: buttonRect, data: buildHoverPanelData())
        hoverPanel = panel
    }

    private func showStockKline(_ quote: StockQuote) {
        let controller = stockKlineController ?? StockKlineWindowController { [stockTrendService] code, range, force in
            try await stockTrendService.fetch(code: code, range: range, force: force)
        }
        stockKlineController = controller
        isHoverPanelPinned = false
        hoverPanel?.dismiss()
        do {
            try controller.show(quote: quote)
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法打开 K 线图"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func updateHoverPanelContent() {
        hoverPanel?.updateContent(data: buildHoverPanelData())
    }
}

enum HoverPanelInteraction {
    static func shouldDismiss(pinned: Bool, overButton: Bool, overPanel: Bool) -> Bool {
        !pinned && !overButton && !overPanel
    }

    static func contains(_ point: NSPoint, button: NSRect, panel: NSRect) -> Bool {
        if button.contains(point) || panel.contains(point) { return true }
        guard panel.maxY <= button.minY else { return false }
        let left = max(button.minX, panel.minX)
        let right = min(button.maxX, panel.maxX)
        guard right > left else { return false }
        return NSRect(
            x: left, y: panel.maxY,
            width: right - left, height: button.minY - panel.maxY
        ).contains(point)
    }

    static func containsPopover(_ point: NSPoint, panel: NSRect, popup: NSRect) -> Bool {
        if popup.contains(point) { return true }
        let lower = max(panel.minY, popup.minY)
        let upper = min(panel.maxY, popup.maxY)
        guard upper > lower else { return false }
        if popup.minX >= panel.maxX {
            return NSRect(x: panel.maxX, y: lower, width: popup.minX - panel.maxX, height: upper - lower).contains(point)
        }
        if panel.minX >= popup.maxX {
            return NSRect(x: popup.maxX, y: lower, width: panel.minX - popup.maxX, height: upper - lower).contains(point)
        }
        return false
    }

    static func crossesToPopover(_ point: NSPoint, from row: NSRect, to popup: NSRect) -> Bool {
        if popup.contains(point) { return true }
        let startX = popup.midX < row.midX ? row.minX : row.maxX
        let endX = popup.midX < row.midX ? popup.maxX : popup.minX
        let distance = endX - startX
        guard distance != 0 else { return false }
        let fraction = (point.x - startX) / distance
        guard (0...1).contains(fraction) else { return false }
        let centerY = row.midY + (popup.midY - row.midY) * fraction
        let halfHeight = row.height / 2 + (popup.height - row.height) / 2 * fraction
        return abs(point.y - centerY) <= halfHeight
    }

    static func quoteCode(
        at point: NSPoint,
        titles: [String: NSRect],
        prices: [String: NSRect]
    ) -> String? {
        for (code, frame) in titles where frame.contains(point) { return code }
        for (code, frame) in prices where frame.contains(point) { return code }
        return nil
    }
}

struct HoverPanelData {
    let provider: String
    let price: String
    let changeAmount: String
    let changePercent: String
    let isNegative: Bool?
    let updateTime: String
    let refreshInterval: String
    let alertInfo: String
    let market: MarketData
    let stocks: [StockRow]
    /// 分币种的持仓汇总（没有持仓时为空）
    let summaries: [HoldingSummary]
    let holidays: [String: String]
}

// MARK: - Hover Detail Panel

@MainActor
final class HoverPanel {
    var goldProvider: GoldProvider?
    var loadGoldTrend: ((GoldProvider, Date, Date) async throws -> GoldTrend)?
    var loadStockTrend: ((String, StockTrendRange) async throws -> StockTrend)?
    var onOpenStockKline: ((StockQuote) -> Void)?
    private var window: NSPanel?
    private var buttonRect: NSRect = .zero
    private var displayedStocks: [String: StockRow] = [:]
    private var displayedHolidays: [String: String] = [:]
    private var hoveredQuoteCode: String?
    private var stockTrendCode: String?
    private var stockTrendPopover: StockTrendPopover?
    private var stockLineTask: Task<Void, Never>?
    private var stockKTask: Task<Void, Never>?
    private var stockLineToken = UUID()
    private var stockKToken = UUID()
    private var stockTrendAnchor: NSRect?
    private let goldSparkline = GoldHoverSparkline()
    private let goldTrendRange = NSSegmentedControl()
    private let goldTrendSummary = NSTextField(labelWithString: "正在读取金价记录…")
    private var goldTrendTask: Task<Void, Never>?
    private var goldTrendToken = UUID()
    private var lastGoldTrendMinute: Int64?

    // Mutable labels for live updates
    private var priceLabel: NSTextField?
    private var changeLabel: NSTextField?
    private var infoValueLabels: [String: NSTextField] = [:]
    private var marketValueLabels: [String: NSTextField] = [:]
    private var stockValueLabels: [String: NSTextField] = [:]
    private var stockTitleLabels: [String: NSTextField] = [:]
    private var stockVolumeLabels: [String: NSTextField] = [:]
    /// 左右两个未读徽标（左＝微信，右＝微信小号）
    private var stockSharesLabels: [String: NSTextField] = [:]
    private var stockCostLabels: [String: NSTextField] = [:]
    private var stockFloatingLabels: [String: NSTextField] = [:]
    private var stockProfitLabels: [String: NSTextField] = [:]
    private var summaryLabels: [String: NSTextField] = [:]

    // 自选行：名称、量能、现价、当日盈亏、股数、成本、浮动盈亏。
    // 面板宽 = 内边距 × 2 + 六个间隙 + 七列宽度，这条等式有测试锁住。
    // 数值列宽度按实测的最宽内容定：股数 "1,100,000" 55.6pt、现价 "3936.52  -0.39%" 93.6pt、
    // 盈亏 "-1,234,567" 62.5pt；名称列吃剩余宽度（最宽 129.9pt）。
    static let panelWidth: CGFloat = 780
    static let padding: CGFloat = 16
    static let columnGap: CGFloat = 8
    static let volumeColumnWidth: CGFloat = 74
    static let sharesColumnWidth: CGFloat = 58
    static let costColumnWidth: CGFloat = 56
    static let priceColumnWidth: CGFloat = 96
    static let profitColumnWidth: CGFloat = 110
    static let floatingColumnWidth: CGFloat = 174
    /// 名称列吃剩余宽度。列多了之后这列变窄，加列时记得一起调 panelWidth
    static let nameColumnWidth: CGFloat = panelWidth - padding * 2 - columnGap * 6
        - volumeColumnWidth - sharesColumnWidth - costColumnWidth
        - priceColumnWidth - profitColumnWidth - floatingColumnWidth

    // 列表头文字（列宽测试会拿它们量宽度）
    static let volumeHeader = "量能"
    static let sharesHeader = "股数"
    static let costHeader = "成本"
    static let priceHeader = "现价"
    static let profitHeader = "当日盈亏"
    static let floatingHeader = "浮动盈亏"

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    var frame: NSRect {
        window?.frame ?? .zero
    }

    func containsInteraction(_ point: NSPoint, button: NSRect) -> Bool {
        if HoverPanelInteraction.contains(point, button: button, panel: frame) { return true }
        guard let popup = stockTrendPopover, popup.isVisible else { return false }
        return HoverPanelInteraction.containsPopover(point, panel: frame, popup: popup.frame)
    }

    func show(below buttonRect: NSRect, data: HoverPanelData) {
        self.buttonRect = buttonRect

        let panelWidth = Self.panelWidth
        let padding = Self.padding
        let columnGap = Self.columnGap
        let labelColor = NSColor(white: 0.5, alpha: 1)
        let valueColor = NSColor(white: 0.85, alpha: 1)
        let sectionTitleColor = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.0, alpha: 1)

        // Container
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(white: 0.14, alpha: 0.96).cgColor
        container.layer?.cornerRadius = 12
        container.layer?.borderColor = NSColor(white: 0.3, alpha: 0.5).cgColor
        container.layer?.borderWidth = 0.5

        // --- Top section: Provider + Price + Change ---
        let providerLabel = NSTextField(labelWithString: data.provider)
        providerLabel.font = .systemFont(ofSize: 12, weight: .medium)
        providerLabel.textColor = labelColor
        providerLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(providerLabel)

        let pLabel = NSTextField(labelWithString: "\u{00A5} " + data.price)
        pLabel.font = .monospacedDigitSystemFont(ofSize: 26, weight: .bold)
        pLabel.textColor = .white
        pLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(pLabel)
        self.priceLabel = pLabel

        let cLabel = NSTextField(labelWithString: "\(data.changeAmount)  \(data.changePercent)")
        cLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        cLabel.textColor = changeColor(for: data.isNegative)
        cLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(cLabel)
        self.changeLabel = cLabel

        goldTrendRange.segmentCount = 4
        for (index, range) in GoldTrendRange.allCases.prefix(4).enumerated() {
            goldTrendRange.setLabel(range.title, forSegment: index)
        }
        goldTrendRange.selectedSegment = GoldTrendRange.day.rawValue
        goldTrendRange.target = self
        goldTrendRange.action = #selector(goldTrendRangeChanged)
        goldTrendRange.controlSize = .small
        goldTrendRange.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(goldTrendRange)

        goldTrendSummary.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        goldTrendSummary.identifier = NSUserInterfaceItemIdentifier("goldTrendSummary")
        goldTrendSummary.textColor = valueColor
        goldTrendSummary.lineBreakMode = .byTruncatingTail
        goldTrendSummary.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(goldTrendSummary)
        goldSparkline.translatesAutoresizingMaskIntoConstraints = false
        goldSparkline.onHover = { [weak self] sample in self?.updateGoldTrendSummary(hovered: sample) }
        container.addSubview(goldSparkline)

        // --- Divider 1 ---
        let divider1 = makeDivider()
        container.addSubview(divider1)

        // --- Market data section ---
        let marketTitle = NSTextField(labelWithString: "行情数据")
        marketTitle.font = .systemFont(ofSize: 11, weight: .semibold)
        marketTitle.textColor = sectionTitleColor
        marketTitle.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(marketTitle)

        let m = data.market
        let marketRows: [(key: String, title: String, value: String, raise: Double)] = [
            ("londonGold", "伦敦金", formatValueWithPercent(price: m.londonGold.price, raisePercent: m.londonGold.raisePercent), m.londonGold.raise),
            ("goldTD", "黄金T+D", formatValueWithPercent(price: m.goldTD.price, raisePercent: m.goldTD.raisePercent), m.goldTD.raise),
            ("converted", "伦敦金换算 (¥/g)", m.convertedPrice > 0 ? String(format: "%.2f", m.convertedPrice) : "--", 0),
            ("premium", "溢价 (¥/g)", m.convertedPrice > 0 ? String(format: "%+.2f", m.premium) : "--", m.premium),
            ("usdcnh", "离岸人民币", formatValueWithPercent(price: m.usdCnh.price, raisePercent: m.usdCnh.raisePercent), m.usdCnh.raise),
            ("dxy", "美元指数", formatValueWithPercent(price: m.dollarIndex.price, raisePercent: m.dollarIndex.raisePercent), m.dollarIndex.raise),
        ]

        var marketLabelPairs: [(NSTextField, NSTextField)] = []
        for row in marketRows {
            let tl = NSTextField(labelWithString: row.title)
            tl.font = .systemFont(ofSize: 11, weight: .regular)
            tl.textColor = labelColor
            tl.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(tl)

            let vl = NSTextField(labelWithString: row.value)
            vl.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            vl.alignment = .right
            vl.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(vl)

            if row.key == "converted" {
                vl.textColor = valueColor
            } else {
                vl.textColor = raisedColor(row.raise, fallback: valueColor)
            }

            marketLabelPairs.append((tl, vl))
            marketValueLabels[row.key] = vl
        }

        // --- 自选行情 section ---
        // 行数恒等于 StockWatchlist.entries（没数据的先占位显示 "--"），
        // 因为面板高度是在 show() 里一次性算出来的。
        let stockSectionTitle = NSTextField(labelWithString: "自选行情")
        stockSectionTitle.font = .systemFont(ofSize: 11, weight: .semibold)
        stockSectionTitle.textColor = sectionTitleColor
        stockSectionTitle.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stockSectionTitle)

        // 名称列：唯一允许被截断的一列，所以压缩阻力最低
        func makeStockTitleLabel() -> NSTextField {
            let label = NSTextField(labelWithString: "")
            // 名称列的颜色要和其他标签一致（拆列时漏了这行，导致名称变成系统默认的亮白）
            label.textColor = labelColor
            label.lineBreakMode = .byTruncatingTail
            label.usesSingleLineMode = true
            label.maximumNumberOfLines = 1
            // 预算不够时只截断名称；两侧都不要用 .required，否则真挤不下时会打
            // "Unable to simultaneously satisfy constraints"。其余列 751 保证数字永远完整。
            label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(749), for: .horizontal)
            label.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(label)
            return label
        }

        /// 分组标题。用区块标题那档颜色，和普通行区分开
        func makeGroupHeader(_ title: String) -> NSTextField {
            let label = makeStockTitleLabel()
            label.stringValue = title
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = sectionTitleColor
            return label
        }

        func makeStockCell(_ text: String, weight: NSFont.Weight, color: NSColor) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: weight)
            label.textColor = color
            // 整张表都左对齐：每列起始位置固定，读起来是整齐的表格
            label.alignment = .left
            label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(751), for: .horizontal)
            label.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(label)
            return label
        }

        typealias StockCells = (
            title: NSTextField, volume: NSTextField, value: NSTextField,
            profit: NSTextField, shares: NSTextField, cost: NSTextField, floating: NSTextField
        )
        var stockRowCells: [StockCells] = []

        // 列表头。名称格给一个空格而不是空串：NSTextField 空串的固有高度是 0，
        // 会把这一行压扁（行高取自名称格）。
        let headerTitle = makeStockTitleLabel()
        headerTitle.stringValue = " "
        stockRowCells.append((
            headerTitle,
            makeStockCell(Self.volumeHeader, weight: .medium, color: labelColor),
            makeStockCell(Self.priceHeader, weight: .regular, color: labelColor),
            makeStockCell(Self.profitHeader, weight: .regular, color: labelColor),
            makeStockCell(Self.sharesHeader, weight: .regular, color: labelColor),
            makeStockCell(Self.costHeader, weight: .regular, color: labelColor),
            makeStockCell(Self.floatingHeader, weight: .regular, color: labelColor)
        ))

        // 按市场分组：组标题当成一行插进同一个数组，复用下面那套行约束，
        // 不必给循环加「这行是标题」的特例。
        // 只有一组时不插 —— 全是 A股 的时候顶个「A股」是噪声
        let showsGroupTitles = StockGrouping.groups(data.stocks).count > 1
        var currentGroupTitle: String?

        for row in StockGrouping.displayRows(data.stocks) {
            let quote = row.quote
            let now = Date()

            if showsGroupTitles {
                let groupTitle = StockGrouping.title(for: row)
                if groupTitle != currentGroupTitle {
                    currentGroupTitle = groupTitle
                    stockRowCells.append((
                        makeGroupHeader(groupTitle),
                        makeStockCell("", weight: .regular, color: labelColor),
                        makeStockCell("", weight: .regular, color: labelColor),
                        makeStockCell("", weight: .regular, color: labelColor),
                        makeStockCell("", weight: .regular, color: labelColor),
                        makeStockCell("", weight: .regular, color: labelColor),
                        makeStockCell("", weight: .regular, color: labelColor)
                    ))
                }
            }

            // 名称单独一列；倍数与「放量/缩量」各占一列，这样数字才能竖向对齐
            let tl = makeStockTitleLabel()
            tl.stringValue = row.displayName(at: now, holidays: data.holidays)
            tl.toolTip = row.quoteTooltip(at: now, holidays: data.holidays)

            let volumeLabel = makeStockCell(
                StockVolume.volumeText(row.volumeRatio),
                weight: .medium,
                color: HoverPalette.volumeColor(for: StockVolume.word(for: row.volumeRatio))
            )

            let sharesLabel = makeStockCell(row.sharesText, weight: .regular, color: valueColor)
            let costLabel = makeStockCell(row.costText, weight: .regular, color: valueColor)
            let vl = makeStockCell(
                formatValueWithPercent(price: quote.price, raisePercent: quote.raisePercent),
                weight: .medium,
                color: raisedColor(quote.raise, fallback: valueColor)
            )
            vl.toolTip = tl.toolTip
            let profitLabel = makeStockCell(
                row.profitLossText,
                weight: .medium,
                color: HoverPalette.trendColor(row.profitLoss, fallback: valueColor)
            )

            let floatingLabel = makeStockCell(
                row.floatingProfitText,
                weight: .medium,
                color: HoverPalette.trendColor(row.floatingProfit, fallback: valueColor)
            )

            stockRowCells.append((tl, volumeLabel, vl, profitLabel, sharesLabel, costLabel, floatingLabel))
            stockTitleLabels[quote.code] = tl
            stockVolumeLabels[quote.code] = volumeLabel
            stockSharesLabels[quote.code] = sharesLabel
            stockCostLabels[quote.code] = costLabel
            stockFloatingLabels[quote.code] = floatingLabel
            stockValueLabels[quote.code] = vl
            stockProfitLabels[quote.code] = profitLabel
        }

        // --- Divider 2 ---
        let divider2 = makeDivider()
        container.addSubview(divider2)

        // --- Info section ---
        let infoRows: [(key: String, title: String, value: String)] = [
            ("updateTime", "更新时间", data.updateTime),
            ("refreshInterval", "刷新频率", data.refreshInterval),
            ("alert", "价格提醒", data.alertInfo),
            ("quoteTime", "报价时间", "悬停股票名称或现价查看"),
        ]

        var infoLabelPairs: [(NSTextField, NSTextField)] = []
        for row in infoRows {
            let tl = NSTextField(labelWithString: row.title)
            tl.font = .systemFont(ofSize: 11, weight: .regular)
            tl.textColor = labelColor
            tl.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(tl)

            let vl = NSTextField(labelWithString: row.value)
            vl.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            vl.textColor = valueColor
            vl.alignment = .right
            vl.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(vl)

            infoLabelPairs.append((tl, vl))
            infoValueLabels[row.key] = vl
        }

        // --- Layout ---
        var constraints: [NSLayoutConstraint] = [
            providerLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: padding),
            providerLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),

            pLabel.topAnchor.constraint(equalTo: providerLabel.bottomAnchor, constant: 4),
            pLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),

            cLabel.topAnchor.constraint(equalTo: pLabel.bottomAnchor, constant: 2),
            cLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),

            goldTrendRange.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
            goldTrendRange.topAnchor.constraint(equalTo: providerLabel.topAnchor),
            goldTrendSummary.leadingAnchor.constraint(equalTo: goldSparkline.leadingAnchor),
            goldTrendSummary.trailingAnchor.constraint(equalTo: goldTrendRange.trailingAnchor),
            goldTrendSummary.topAnchor.constraint(equalTo: goldTrendRange.bottomAnchor, constant: 2),
            goldSparkline.leadingAnchor.constraint(equalTo: container.trailingAnchor, constant: -370),
            goldSparkline.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
            goldSparkline.topAnchor.constraint(equalTo: goldTrendSummary.bottomAnchor, constant: 2),
            goldSparkline.bottomAnchor.constraint(lessThanOrEqualTo: divider1.topAnchor, constant: -3),
            goldSparkline.heightAnchor.constraint(equalToConstant: 28),

            divider1.topAnchor.constraint(equalTo: cLabel.bottomAnchor, constant: 12),
            divider1.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
            divider1.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
            divider1.heightAnchor.constraint(equalToConstant: 0.5),

            marketTitle.topAnchor.constraint(equalTo: divider1.bottomAnchor, constant: 10),
            marketTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
        ]

        var prev = marketTitle.bottomAnchor
        for (i, (tl, vl)) in marketLabelPairs.enumerated() {
            let top: CGFloat = i == 0 ? 8 : 5
            constraints.append(contentsOf: [
                tl.topAnchor.constraint(equalTo: prev, constant: top),
                tl.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
                vl.centerYAnchor.constraint(equalTo: tl.centerYAnchor),
                vl.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
                vl.leadingAnchor.constraint(greaterThanOrEqualTo: tl.trailingAnchor, constant: 8),
            ])
            prev = tl.bottomAnchor
        }

        constraints.append(contentsOf: [
            divider2.topAnchor.constraint(equalTo: prev, constant: 10),
            divider2.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
            divider2.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
            divider2.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        prev = divider2.bottomAnchor
        constraints.append(contentsOf: [
            stockSectionTitle.topAnchor.constraint(equalTo: prev, constant: 10),
            stockSectionTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
        ])

        prev = stockSectionTitle.bottomAnchor
        for (i, cells) in stockRowCells.enumerated() {
            let top: CGFloat = i == 0 ? 8 : 5
            // 每列都是固定宽度、左对齐，所以每行的每一列都从同一 x 开始 —— 这样才齐
            constraints.append(contentsOf: [
                cells.title.topAnchor.constraint(equalTo: prev, constant: top),
                cells.title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
                cells.title.widthAnchor.constraint(equalToConstant: Self.nameColumnWidth),

                cells.volume.leadingAnchor.constraint(equalTo: cells.title.trailingAnchor, constant: columnGap),
                cells.volume.centerYAnchor.constraint(equalTo: cells.title.centerYAnchor),
                cells.volume.widthAnchor.constraint(equalToConstant: Self.volumeColumnWidth),

                cells.value.leadingAnchor.constraint(equalTo: cells.volume.trailingAnchor, constant: columnGap),
                cells.value.centerYAnchor.constraint(equalTo: cells.title.centerYAnchor),
                cells.value.widthAnchor.constraint(equalToConstant: Self.priceColumnWidth),

                cells.profit.leadingAnchor.constraint(equalTo: cells.value.trailingAnchor, constant: columnGap),
                cells.profit.centerYAnchor.constraint(equalTo: cells.title.centerYAnchor),
                cells.profit.widthAnchor.constraint(equalToConstant: Self.profitColumnWidth),

                cells.shares.leadingAnchor.constraint(equalTo: cells.profit.trailingAnchor, constant: columnGap),
                cells.shares.centerYAnchor.constraint(equalTo: cells.title.centerYAnchor),
                cells.shares.widthAnchor.constraint(equalToConstant: Self.sharesColumnWidth),

                cells.cost.leadingAnchor.constraint(equalTo: cells.shares.trailingAnchor, constant: columnGap),
                cells.cost.centerYAnchor.constraint(equalTo: cells.title.centerYAnchor),
                cells.cost.widthAnchor.constraint(equalToConstant: Self.costColumnWidth),

                cells.floating.leadingAnchor.constraint(equalTo: cells.cost.trailingAnchor, constant: columnGap),
                cells.floating.centerYAnchor.constraint(equalTo: cells.title.centerYAnchor),
                cells.floating.widthAnchor.constraint(equalToConstant: Self.floatingColumnWidth),
            ])
            prev = cells.title.bottomAnchor
        }

        // --- 持仓总览（分币种，不同币种不相加）---
        if !data.summaries.isEmpty {
            let summaryTitle = NSTextField(labelWithString: "持仓总览")
            summaryTitle.font = .systemFont(ofSize: 11, weight: .semibold)
            summaryTitle.textColor = sectionTitleColor
            summaryTitle.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(summaryTitle)
            constraints.append(contentsOf: [
                summaryTitle.topAnchor.constraint(equalTo: prev, constant: 10),
                summaryTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
            ])
            prev = summaryTitle.bottomAnchor

            for summary in data.summaries {
                let line = NSTextField(labelWithString: summary.lineText)
                line.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                line.textColor = valueColor
                line.lineBreakMode = .byTruncatingTail
                line.toolTip = summary.lineText
                line.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(line)
                summaryLabels[summary.currency] = line
                constraints.append(contentsOf: [
                    line.topAnchor.constraint(equalTo: prev, constant: 5),
                    line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
                    line.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -padding),
                ])
                prev = line.bottomAnchor
            }
        }

        // --- Divider 3 (信息段) ---
        let divider3 = makeDivider()
        container.addSubview(divider3)
        constraints.append(contentsOf: [
            divider3.topAnchor.constraint(equalTo: prev, constant: 10),
            divider3.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
            divider3.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
            divider3.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        prev = divider3.bottomAnchor
        for (i, (tl, vl)) in infoLabelPairs.enumerated() {
            let top: CGFloat = i == 0 ? 8 : 5
            constraints.append(contentsOf: [
                tl.topAnchor.constraint(equalTo: prev, constant: top),
                tl.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: padding),
                vl.centerYAnchor.constraint(equalTo: tl.centerYAnchor),
                vl.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -padding),
                vl.leadingAnchor.constraint(greaterThanOrEqualTo: tl.trailingAnchor, constant: 8),
            ])
            prev = tl.bottomAnchor
        }

        constraints.append(prev.constraint(equalTo: container.bottomAnchor, constant: -padding))
        NSLayoutConstraint.activate(constraints)

        // Size and position — force a layout pass first so fittingSize is accurate
        container.translatesAutoresizingMaskIntoConstraints = false
        // Give container a temporary width constraint so it can resolve height
        let tempWidthConstraint = container.widthAnchor.constraint(equalToConstant: panelWidth)
        tempWidthConstraint.isActive = true
        container.layoutSubtreeIfNeeded()
        tempWidthConstraint.isActive = false

        let fittingSize = container.fittingSize
        // Guard against zero/negative dimensions which cause the WindowServer error
        let panelHeight = max(fittingSize.height, 100)
        let panelX = buttonRect.midX - panelWidth / 2
        let panelY = buttonRect.minY - panelHeight - 4

        // Clamp to screen bounds
        let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let clampedX = max(screenFrame.minX, min(panelX, screenFrame.maxX - panelWidth))
        let clampedY = max(screenFrame.minY, min(panelY, screenFrame.maxY - panelHeight))

        let panel = NSPanel(
            contentRect: NSRect(x: clampedX, y: clampedY, width: panelWidth, height: panelHeight),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.contentView = container
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 1
        }

        self.window = panel
        displayedStocks = Dictionary(data.stocks.map { ($0.quote.code, $0) }, uniquingKeysWith: { first, _ in first })
        displayedHolidays = data.holidays
        refreshGoldTrend()
    }

    func updateHoveredQuote(at screenPoint: NSPoint) {
        guard let window, let content = window.contentView else { return }
        if let popup = stockTrendPopover, popup.isVisible,
           HoverPanelInteraction.containsPopover(screenPoint, panel: window.frame, popup: popup.frame) {
            popup.updateHover(at: screenPoint)
            return
        }
        let inWindow = window.convertFromScreen(NSRect(origin: screenPoint, size: .zero)).origin
        let point = content.convert(inWindow, from: nil)
        goldSparkline.updateHover(at: goldSparkline.convert(point, from: content))
        hoveredQuoteCode = HoverPanelInteraction.quoteCode(
            at: point,
            titles: stockTitleLabels.mapValues(\.frame),
            prices: stockValueLabels.mapValues(\.frame)
        )
        if hoveredQuoteCode == nil, let popup = stockTrendPopover, popup.isVisible,
           let anchor = stockTrendAnchor,
           HoverPanelInteraction.crossesToPopover(screenPoint, from: anchor, to: popup.frame) {
            popup.updateHover(at: screenPoint)
            return
        }
        refreshHoveredQuote()
        updateStockTrend(for: hoveredQuoteCode)
    }

    private func updateStockTrend(for code: String?) {
        guard let code, let row = displayedStocks[code],
              let market = StockMarket.forCode(code), market != .unitedStates,
              let window, let content = window.contentView,
              let title = stockTitleLabels[code] else {
            dismissStockTrend()
            return
        }
        guard stockTrendCode != code || stockTrendPopover?.isVisible != true else { return }
        stockTrendCode = code
        let popup = stockTrendPopover ?? StockTrendPopover()
        stockTrendPopover = popup
        popup.onRangeChange = { [weak self] in self?.requestStockLine(after: .zero) }
        popup.onKRangeChange = { [weak self] in self?.requestStockK(after: .zero) }
        popup.onOpenKline = { [weak self] quote in self?.onOpenStockKline?(quote) }
        let rowFrame = window.convertToScreen(content.convert(title.frame, to: nil))
        stockTrendAnchor = rowFrame
        popup.show(code: code, name: row.quote.name, market: market, quote: row.quote,
                   row: rowFrame, alongside: window.frame)
        requestStockLine(after: .milliseconds(180))
        requestStockK(after: .milliseconds(180))
    }

    private func requestStockLine(after delay: Duration) {
        stockLineToken = UUID()
        let token = stockLineToken
        stockLineTask?.cancel()
        guard let code = stockTrendCode, let popup = stockTrendPopover,
              let loadStockTrend else { return }
        let range = popup.range
        popup.showLineLoading()
        stockLineTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: delay)
                let trend = try await loadStockTrend(code, range)
                guard !Task.isCancelled, self.stockLineToken == token, self.stockTrendCode == code else { return }
                popup.showLine(trend)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.stockLineToken == token, self.stockTrendCode == code else { return }
                popup.showLineError(error)
                NSLog("MarketBar: stock line %@ failed: %@", code, error.localizedDescription)
            }
            self.stockLineTask = nil
        }
    }

    private func requestStockK(after delay: Duration) {
        stockKToken = UUID()
        let token = stockKToken
        stockKTask?.cancel()
        guard let code = stockTrendCode, let popup = stockTrendPopover,
              let loadStockTrend else { return }
        let range = popup.kRange
        popup.showKLoading()
        stockKTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: delay)
                let trend = try await loadStockTrend(code, range)
                guard !Task.isCancelled, self.stockKToken == token, self.stockTrendCode == code else { return }
                popup.showK(trend)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.stockKToken == token, self.stockTrendCode == code else { return }
                popup.showKError(error)
                NSLog("MarketBar: stock K-line %@ failed: %@", code, error.localizedDescription)
            }
            self.stockKTask = nil
        }
    }

    private func dismissStockTrend() {
        guard stockTrendCode != nil else { return }
        stockTrendCode = nil
        stockTrendAnchor = nil
        stockLineToken = UUID()
        stockKToken = UUID()
        stockLineTask?.cancel()
        stockKTask?.cancel()
        stockLineTask = nil
        stockKTask = nil
        stockTrendPopover?.dismiss()
    }

    @objc private func goldTrendRangeChanged() {
        lastGoldTrendMinute = nil
        refreshGoldTrend()
    }

    private func refreshGoldTrend() {
        let now = Date()
        let minute = Int64(now.timeIntervalSince1970 / 60)
        guard lastGoldTrendMinute != minute else { return }
        lastGoldTrendMinute = minute
        goldTrendToken = UUID()
        let token = goldTrendToken
        goldTrendTask?.cancel()
        goldSparkline.trend = nil
        guard let goldProvider, let loadGoldTrend,
              let range = GoldTrendRange(rawValue: goldTrendRange.selectedSegment) else {
            goldTrendSummary.stringValue = "暂无本地趋势数据"
            return
        }
        goldTrendSummary.stringValue = "正在读取\(range.title)金价…"
        do {
            let (start, end) = try range.dates(now: now)
            goldTrendTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let trend = try await loadGoldTrend(goldProvider, start, end)
                    guard !Task.isCancelled, self.goldTrendToken == token else { return }
                    self.goldSparkline.trend = trend
                    self.updateGoldTrendSummary(hovered: nil)
                } catch {
                    guard !Task.isCancelled, self.goldTrendToken == token else { return }
                    self.goldTrendSummary.stringValue = "趋势读取失败（查看提示）"
                    self.goldTrendSummary.toolTip = error.localizedDescription
                    NSLog("MarketBar: gold hover trend failed: %@", error.localizedDescription)
                }
                self.goldTrendTask = nil
            }
        } catch {
            goldTrendSummary.stringValue = "无法选择该时间范围"
            goldTrendSummary.toolTip = error.localizedDescription
        }
    }

    private func updateGoldTrendSummary(hovered: GoldHistorySample?) {
        if let hovered {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM/dd HH:mm"
            goldTrendSummary.stringValue = String(
                format: "%@ · ¥%.2f / 克", formatter.string(from: hovered.sampledAt), hovered.price
            )
        } else if let trend = goldSparkline.trend, let high = trend.high, let low = trend.low {
            let formatter = DateFormatter()
            formatter.dateFormat = Calendar.current.isDateInToday(trend.first?.sampledAt ?? trend.start)
                ? "HH:mm" : "MM/dd HH:mm"
            goldTrendSummary.stringValue = String(
                format: "最高 ¥%.2f · 最低 ¥%.2f / 克 · 始 %@",
                high.price, low.price, formatter.string(from: trend.first?.sampledAt ?? trend.start)
            )
            let complete = DateFormatter()
            complete.dateStyle = .medium
            complete.timeStyle = .short
            if let first = trend.first, let last = trend.last {
                goldTrendSummary.toolTip = "仅显示已采集时段：\(complete.string(from: first.sampledAt)) 至 \(complete.string(from: last.sampledAt))；空档不补线"
            }
        } else if goldSparkline.trend != nil {
            goldTrendSummary.stringValue = "所选范围暂无采集记录"
        }
        if hovered != nil || goldSparkline.trend?.samples.isEmpty == true {
            goldTrendSummary.toolTip = goldTrendSummary.stringValue
        }
    }

    private func refreshHoveredQuote() {
        guard let label = infoValueLabels["quoteTime"] else { return }
        let row = hoveredQuoteCode.flatMap { displayedStocks[$0] }
        let now = Date()
        let text = row?.quoteTimeSummary(at: now, holidays: displayedHolidays) ?? "悬停股票名称或现价查看"
        if label.stringValue != text { label.stringValue = text }
        let tooltip = row?.quoteTooltip(at: now, holidays: displayedHolidays)
        if label.toolTip != tooltip { label.toolTip = tooltip }
    }

    func updateContent(data: HoverPanelData) {
        if Set(summaryLabels.keys) != Set(data.summaries.map(\.currency)) {
            let anchor = buttonRect
            dismiss()
            show(below: anchor, data: data)
            return
        }
        for summary in data.summaries {
            let text = summary.lineText
            if summaryLabels[summary.currency]?.stringValue != text {
                summaryLabels[summary.currency]?.stringValue = text
                summaryLabels[summary.currency]?.toolTip = text
            }
        }
        displayedStocks = Dictionary(data.stocks.map { ($0.quote.code, $0) }, uniquingKeysWith: { first, _ in first })
        if let stockTrendCode, displayedStocks[stockTrendCode] == nil { dismissStockTrend() }
        if let stockTrendCode, let quote = displayedStocks[stockTrendCode]?.quote,
           let market = StockMarket.forCode(stockTrendCode) {
            stockTrendPopover?.updateQuote(quote, market: market)
        }
        displayedHolidays = data.holidays
        refreshGoldTrend()
        refreshHoveredQuote()
        priceLabel?.stringValue = "\u{00A5} " + data.price
        changeLabel?.stringValue = "\(data.changeAmount)  \(data.changePercent)"
        changeLabel?.textColor = changeColor(for: data.isNegative)

        infoValueLabels["updateTime"]?.stringValue = data.updateTime
        infoValueLabels["refreshInterval"]?.stringValue = data.refreshInterval
        infoValueLabels["alert"]?.stringValue = data.alertInfo

        let m = data.market
        let fallback = NSColor(white: 0.85, alpha: 1)

        marketValueLabels["londonGold"]?.stringValue = formatValueWithPercent(price: m.londonGold.price, raisePercent: m.londonGold.raisePercent)
        marketValueLabels["londonGold"]?.textColor = raisedColor(m.londonGold.raise, fallback: fallback)

        marketValueLabels["goldTD"]?.stringValue = formatValueWithPercent(price: m.goldTD.price, raisePercent: m.goldTD.raisePercent)
        marketValueLabels["goldTD"]?.textColor = raisedColor(m.goldTD.raise, fallback: fallback)

        marketValueLabels["converted"]?.stringValue = m.convertedPrice > 0 ? String(format: "%.2f", m.convertedPrice) : "--"

        marketValueLabels["premium"]?.stringValue = m.convertedPrice > 0 ? String(format: "%+.2f", m.premium) : "--"
        marketValueLabels["premium"]?.textColor = raisedColor(m.premium, fallback: fallback)

        marketValueLabels["usdcnh"]?.stringValue = formatValueWithPercent(price: m.usdCnh.price, raisePercent: m.usdCnh.raisePercent)
        marketValueLabels["usdcnh"]?.textColor = raisedColor(m.usdCnh.raise, fallback: fallback)

        marketValueLabels["dxy"]?.stringValue = formatValueWithPercent(price: m.dollarIndex.price, raisePercent: m.dollarIndex.raisePercent)
        marketValueLabels["dxy"]?.textColor = raisedColor(m.dollarIndex.raise, fallback: fallback)

        for row in data.stocks {
            let quote = row.quote
            let now = Date()
            let tooltip = row.quoteTooltip(at: now, holidays: data.holidays)
            let priceText = formatValueWithPercent(price: quote.price, raisePercent: quote.raisePercent)
            if stockValueLabels[quote.code]?.stringValue != priceText {
                stockValueLabels[quote.code]?.stringValue = priceText
            }
            stockValueLabels[quote.code]?.textColor = raisedColor(quote.raise, fallback: fallback)
            if stockValueLabels[quote.code]?.toolTip != tooltip {
                stockValueLabels[quote.code]?.toolTip = tooltip
            }
            let titleText = row.displayName(at: now, holidays: data.holidays)
            if stockTitleLabels[quote.code]?.stringValue != titleText {
                stockTitleLabels[quote.code]?.stringValue = titleText
            }
            if stockTitleLabels[quote.code]?.toolTip != tooltip {
                stockTitleLabels[quote.code]?.toolTip = tooltip
            }

            stockVolumeLabels[quote.code]?.stringValue = StockVolume.volumeText(row.volumeRatio)
            stockVolumeLabels[quote.code]?.textColor =
                HoverPalette.volumeColor(for: StockVolume.word(for: row.volumeRatio))

            // 持仓两列：无持仓时是空串（留白）
            stockSharesLabels[quote.code]?.stringValue = row.sharesText
            stockCostLabels[quote.code]?.stringValue = row.costText
            stockFloatingLabels[quote.code]?.stringValue = row.floatingProfitText
            stockFloatingLabels[quote.code]?.textColor = HoverPalette.trendColor(row.floatingProfit, fallback: fallback)
            stockProfitLabels[quote.code]?.stringValue = row.profitLossText
            stockProfitLabels[quote.code]?.textColor = HoverPalette.trendColor(row.profitLoss, fallback: fallback)
        }
    }

    func dismiss() {
        dismissStockTrend()
        goldTrendToken = UUID()
        goldTrendTask?.cancel()
        goldTrendTask = nil
        lastGoldTrendMinute = nil
        guard let window = self.window else { return }
        self.window = nil
        displayedStocks.removeAll()
        displayedHolidays.removeAll()
        hoveredQuoteCode = nil
        priceLabel = nil
        changeLabel = nil
        infoValueLabels.removeAll()
        marketValueLabels.removeAll()
        stockValueLabels.removeAll()
        stockTitleLabels.removeAll()
        stockVolumeLabels.removeAll()
        stockSharesLabels.removeAll()
        stockCostLabels.removeAll()
        stockFloatingLabels.removeAll()
        stockProfitLabels.removeAll()
        summaryLabels.removeAll()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            window.animator().alphaValue = 0
        }, completionHandler: {
            DispatchQueue.main.async {
                window.orderOut(nil)
            }
        })
    }

    // MARK: - Helpers

    private func changeColor(for isNegative: Bool?) -> NSColor {
        guard let isNeg = isNegative else { return .secondaryLabelColor }
        return isNeg ? HoverPalette.fall : HoverPalette.rise
    }

    private func raisedColor(_ raise: Double, fallback: NSColor) -> NSColor {
        HoverPalette.trendColor(raise, fallback: fallback)
    }

    private func formatValueWithPercent(price: String, raisePercent: Double) -> String {
        guard price != "--" else { return price }
        let pctValue = raisePercent * 100
        let truncated = (pctValue * 100).rounded(.towardZero) / 100
        let sign = truncated > 0 ? "+" : ""
        return String(format: "%@  %@%.2f%%", price, sign, truncated)
    }

    /// 给约束降优先级用（列对齐约束不需要 required）
    private func priority(_ constraint: NSLayoutConstraint, _ value: Float) -> NSLayoutConstraint {
        constraint.priority = NSLayoutConstraint.Priority(value)
        return constraint
    }

    private func makeDivider() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(white: 0.3, alpha: 0.5).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }
}

@main
struct MarketBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.mainMenu = makeEditMenu()
        app.run()
    }

    /// 这个菜单**永远不会显示**（app 是 .accessory，没有菜单栏），它的唯一作用是让
    /// ⌘V / ⌘C / ⌘X / ⌘A / ⌘Z 这些编辑快捷键能通过菜单路由进到文本视图。
    /// 不加的话：聊天输入框能打字，但粘贴、复制、全选全都没反应。
    /// （顺带修好了「价格提醒」输入框的同一个问题。）
    static func makeEditMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        mainMenu.addItem(editItem)

        return mainMenu
    }
}
