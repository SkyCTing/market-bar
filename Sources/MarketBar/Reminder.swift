import Foundation

/// 一条提醒：定时（某时刻 + 重复规则）或倒计时（从现在起一段时长）+ 文案 + 提醒方式
struct Reminder: Codable, Equatable, Identifiable, Sendable {
    /// 触发方式
    enum Kind: String, Codable, Equatable, Sendable {
        /// 定时：某个时刻 + 重复规则
        case scheduled
        /// 倒计时：从现在起一段时长，跑完在人物头顶显示剩余时间
        case countdown
    }

    /// 提醒方式，可多选 —— 用户要求两种能各自单开，也能同时开。
    struct Methods: OptionSet, Codable, Equatable, Sendable {
        let rawValue: Int

        /// 宠物冒气泡说出内容 + 响一声
        static let bubble = Methods(rawValue: 1 << 0)
        /// 置顶模态框（会阻塞主线程一整轮刷新，能不弹就不弹）
        static let alert = Methods(rawValue: 1 << 1)
        /// 全屏红色抖动警告（电影里那种 WARNING）。目前只有「8 杯水」会设置它
        static let screenWarning = Methods(rawValue: 1 << 2)

        /// 两个都开 —— 也就是「先气泡，60 秒没人理再弹窗」那条路
        static let `default`: Methods = [.bubble, .alert]

        var title: String {
            let parts: [String] = [
                contains(.bubble) ? "宠物提示" : nil,
                contains(.alert) ? "弹窗" : nil,
                contains(.screenWarning) ? "全屏警告" : nil,
            ].compactMap { $0 }
            return parts.isEmpty ? "不提醒" : parts.joined(separator: " + ")
        }

        init(rawValue: Int) { self.rawValue = rawValue }

        // 存成一个整数，比 {"rawValue": 3} 紧凑，也和 UserDefaults 里的旧数据好相处
        init(from decoder: Decoder) throws {
            rawValue = try decoder.singleValueContainer().decode(Int.self)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    enum Repeat: Codable, Equatable, Sendable {
        case daily
        case weekly(weekday: Int)   // 1=周日 … 7=周六（Calendar 的 weekday 约定）
        case monthly(day: Int)      // 1…31，当月没有这一天就跳过
        case everyDays(interval: Int)  // 每 N 天（从创建那天算起）
        /// 只提醒一次。**哪一天存在 `anchorDay` 里** —— 那个字段本来就是 yyyy-MM-dd
        /// （everyDays 拿它当起算日，once 拿它当那一次的日期），复用它就不必给枚举加负载、
        /// 也就不用改编码形状
        case once

        var title: String {
            switch self {
            case .once: return "只一次"
            case .daily: return "每天"
            case .weekly(let weekday):
                let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
                return "每\(names.indices.contains(weekday) ? names[weekday] : "周")"
            case .monthly(let day): return "每月\(day)号"
            case .everyDays(let interval): return "每\(interval)天"
            }
        }
    }

    var id: UUID = UUID()
    var kind: Kind = .scheduled
    var title: String = "提醒"
    var body: String
    var hour: Int
    var minute: Int
    /// 秒级精度（用户要求）
    var second: Int = 0
    var repeatRule: Repeat = .daily
    /// 勾上 = 节假日（含周末）不提醒；默认不勾 = 照常提醒
    var skipHolidays: Bool = false
    /// 「每 N 天」的起算日（yyyy-MM-dd，北京时间）。创建时写入，编辑不重置
    var anchorDay: String = ""

    // ── 倒计时专用
    /// 时长（秒）
    var countdownSeconds: Int = 0
    /// 本轮计时的起点。为 nil = 没在跑（一次性倒计时响完就置空）
    var countdownStartedAt: Date?
    /// 到点后自动从头再来（番茄钟那种）
    var repeatsCountdown: Bool = false

    /// 提醒方式
    var methods: Methods = .default

    /// 显式声明键：新增字段后要能兼容旧数据（见文件末尾的 init(from:)）
    enum CodingKeys: String, CodingKey {
        case id, kind, title, body, hour, minute, second, repeatRule, skipHolidays, anchorDay
        case countdownSeconds, countdownStartedAt, repeatsCountdown, methods
    }

    var timeText: String { String(format: "%02d:%02d:%02d", hour, minute, second) }

    var summary: String {
        switch kind {
        case .scheduled:
            // 「只一次」要把日期说出来，不然只看到「只一次」不知道是哪天
            if case .once = repeatRule, !anchorDay.isEmpty {
                return "\(anchorDay) \(timeText) · \(body)"
            }
            return "\(timeText)  \(repeatRule.title) · \(body)"
        case .countdown:
            // 与定时那条格式对齐：<前缀>  <重复> · <正文>
            let loop = repeatsCountdown ? "循环" : "一次"
            return "\(CountdownFormat.duration(countdownSeconds))  \(loop) · \(body)"
        }
    }
}

/// 倒计时的时长格式化（纯函数，好单测）
enum CountdownFormat {
    /// 剩余时间："24:59" / "1:02:33" / "1天 02:03:04"
    ///
    /// 秒数向上取整：还剩 0.4 秒时显示 "00:01" 而不是 "00:00"，
    /// 免得「显示 0 了但还没响」这一下让人困惑。
    static func remaining(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60

        if days > 0 { return String(format: "%d天 %02d:%02d:%02d", days, hours, minutes, seconds) }
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    /// 时长的人话说法（菜单与摘要用）："25 分钟" / "1 小时 30 分钟" / "45 秒"
    static func duration(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0 秒" }

        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainder = seconds % 60

        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) 小时") }
        if minutes > 0 { parts.append("\(minutes) 分钟") }
        // 有小时的时候不再报秒，太啰嗦
        if remainder > 0, hours == 0 { parts.append("\(remainder) 秒") }
        return parts.joined(separator: " ")
    }
}

/// 触发判定：纯逻辑，便于单测
enum ReminderScheduler {
    /// 此刻该不该触发（只判断「到点」与「重复规则匹配」，去重交给调用方）
    static func isDue(
        _ reminder: Reminder,
        at date: Date,
        holidays: [String: String] = [:],
        makeupWorkdays: Set<String> = [],
        calendar: Calendar = TradingSession.calendar
    ) -> Bool {
        // 倒计时不看重复规则也不看节假日 —— 它就是「从现在起 N 分钟后叫我」
        if reminder.kind == .countdown {
            guard let deadline = countdownDeadline(reminder) else { return false }
            return date >= deadline
        }

        // 勾了「智能跳过节假日」时，休息日整天不触发。
        // 注意用的是 isRestDay 而不是 isTradingDay：**调休补班的周六/周日算工作日**，照常提醒
        if reminder.skipHolidays,
           MarketCalendar.isRestDay(date, holidays: holidays, makeupWorkdays: makeupWorkdays, calendar: calendar) {
            return false
        }

        let parts = calendar.dateComponents([.hour, .minute, .second, .weekday, .day], from: date)
        guard parts.hour == reminder.hour,
              parts.minute == reminder.minute,
              (parts.second ?? 0) == reminder.second else { return false }

        switch reminder.repeatRule {
        case .once:
            // 日期对不上就不响；对上了时间也已经在上面比过
            return !reminder.anchorDay.isEmpty && anchorDayString(from: date, calendar: calendar) == reminder.anchorDay
        case .daily:
            return true
        case .weekly(let weekday):
            return parts.weekday == weekday
        case .monthly(let day):
            return parts.day == day
        case .everyDays(let interval):
            // 锚点缺失时按「该触发」处理，避免因为数据缺字段漏提醒
            guard let elapsed = daysBetween(reminder.anchorDay, and: date, calendar: calendar) else { return true }
            return elapsed % max(1, interval) == 0
        }
    }

    // MARK: - 倒计时

    /// 倒计时的到点时刻。没在跑（`startedAt` 为空）或时长为 0 时返回 nil。
    static func countdownDeadline(_ reminder: Reminder) -> Date? {
        guard reminder.kind == .countdown,
              let startedAt = reminder.countdownStartedAt,
              reminder.countdownSeconds > 0
        else { return nil }
        return startedAt.addingTimeInterval(TimeInterval(reminder.countdownSeconds))
    }

    /// 头顶那行倒计时文本；没有正在跑的倒计时就返回 nil
    static func remainingText(_ reminder: Reminder, at date: Date) -> String? {
        guard let deadline = countdownDeadline(reminder) else { return nil }
        return CountdownFormat.remaining(deadline.timeIntervalSince(date))
    }

    /// 倒计时响过之后的新状态：勾了循环就从现在重新起算，否则停掉（`startedAt` 置空）。
    ///
    /// 重新起算用「实际响的时刻」而不是「原定到点时刻」：app 睡了一觉醒来发现
    /// 早就过点了的话，用原定时刻会连着补响好几轮。
    static func afterCountdownFired(_ reminder: Reminder, at date: Date) -> Reminder {
        var updated = reminder
        updated.countdownStartedAt = reminder.repeatsCountdown ? date : nil
        return updated
    }

    /// `[start, now]` 这段时间里本该响、却没能响的定时提醒。
    ///
    /// 用来补算定时器迟到、睡眠和模态框阻塞期间错过的提醒。
    ///
    /// 判定方式：`start` 附近的下一次未响过的触发时刻 ≤ `now`。
    /// 返回原定时刻，方便调用方立即记录去重键，避免补响再被下一次弹窗重复补响。
    static func missedScheduled(
        in reminders: [Reminder],
        between start: Date,
        and now: Date,
        firedKeys: Set<String> = [],
        holidays: [String: String] = [:],
        makeupWorkdays: Set<String> = [],
        calendar: Calendar = TradingSession.calendar
    ) -> [(reminder: Reminder, fireDate: Date)] {
        guard now >= start else { return [] }

        return reminders.compactMap { reminder in
            guard reminder.kind == .scheduled else { return nil }
            // 往前挪 1 秒，把「正好落在 start 那一刻」也算进来
            var next = nextFireDate(
                after: start.addingTimeInterval(-1),
                reminder: reminder,
                holidays: holidays,
                makeupWorkdays: makeupWorkdays,
                calendar: calendar
            )
            while let candidate = next, candidate <= now {
                if !firedKeys.contains(fireKey(reminder, at: candidate, calendar: calendar)) {
                    return (reminder, candidate)
                }
                next = nextFireDate(
                    after: candidate,
                    reminder: reminder,
                    holidays: holidays,
                    makeupWorkdays: makeupWorkdays,
                    calendar: calendar
                )
            }
            return nil
        }
    }

    /// 某一天 → "yyyy-MM-dd"（北京时间）。`daysBetween` 的反向操作
    static func anchorDayString(from date: Date, calendar: Calendar = TradingSession.calendar) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TradingSession.timeZone
        return formatter.string(from: date)
    }

    /// "yyyy-MM-dd" + 时分秒 → 具体时刻；日期非法返回 nil
    static func date(
        onDay day: String,
        hour: Int,
        minute: Int,
        second: Int,
        calendar: Calendar = TradingSession.calendar
    ) -> Date? {
        guard !day.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TradingSession.timeZone
        guard let base = formatter.date(from: day) else { return nil }

        var parts = calendar.dateComponents([.year, .month, .day], from: base)
        parts.hour = hour
        parts.minute = minute
        parts.second = second
        return calendar.date(from: parts)
    }

    /// 两个「天」之间差几天（按北京时间的日历日算）；锚点为空/非法返回 nil
    static func daysBetween(_ anchorDay: String, and date: Date, calendar: Calendar = TradingSession.calendar) -> Int? {
        guard !anchorDay.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TradingSession.timeZone
        guard let anchor = formatter.date(from: anchorDay) else { return nil }

        let from = calendar.startOfDay(for: anchor)
        let to = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: from, to: to).day
    }

    /// 去重键：同一条提醒同一分钟只触发一次
    static func fireKey(_ reminder: Reminder, at date: Date, calendar: Calendar = TradingSession.calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return "\(reminder.id.uuidString)-\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
            + "-\(parts.hour ?? 0)-\(parts.minute ?? 0)-\(parts.second ?? 0)"
    }

    /// 下一次触发时间（菜单里显示用）
    /// 一条提醒还会不会响。管理列表要把它显示出来 ——
    /// 否则「已经跑完的倒计时」「没设日期的一次性提醒」和正常提醒在列表里长得一模一样，
    /// 用户只会觉得「这条怎么不响了」却查不出原因
    enum Liveness: Equatable {
        case live
        /// 不循环的倒计时已经跑完（跑完会把 `countdownStartedAt` 清掉）
        case finishedCountdown
        /// 循环倒计时还没启动过
        case idleCountdown
        /// 一次性提醒，但没设日期 —— 排不出下一次
        case missingDate
        /// 一次性提醒，日期已经过去了
        case expiredOnce

        /// 列表里跟在规则后面的提示；nil = 正常，什么都不显示
        var note: String? {
            switch self {
            case .live: return nil
            case .finishedCountdown: return "已结束"
            case .idleCountdown: return "未启动"
            case .missingDate: return "没设日期"
            case .expiredOnce: return "已过期"
            }
        }
    }

    /// 判定「还会不会响」。
    ///
    /// **复用 `nextFireDate`**，不另写一套逻辑 —— 两套判断迟早会和真实调度对不上，
    /// 那时候列表就成了骗人的。
    ///
    /// 只有**确定**的几种才判为死条。其余情况（比如勾了「跳过节假日」、又正好整个
    /// 搜索窗口都是假期）只是暂时排不到，说它失效就是误报，所以一律当正常。
    static func liveness(
        of reminder: Reminder,
        now: Date = Date(),
        holidays: [String: String] = [:],
        makeupWorkdays: Set<String> = []
    ) -> Liveness {
        let next = ReminderScheduler.nextFireDate(
            after: now, reminder: reminder, holidays: holidays, makeupWorkdays: makeupWorkdays
        )
        guard next == nil else { return .live }

        switch reminder.kind {
        case .countdown:
            return reminder.repeatsCountdown ? .idleCountdown : .finishedCountdown
        case .scheduled:
            guard case .once = reminder.repeatRule else { return .live }
            return reminder.anchorDay.isEmpty ? .missingDate : .expiredOnce
        }
    }

    static func nextFireDate(
        after date: Date,
        reminder: Reminder,
        holidays: [String: String] = [:],
        makeupWorkdays: Set<String> = [],
        calendar: Calendar = TradingSession.calendar
    ) -> Date? {
        if reminder.kind == .countdown {
            guard let deadline = countdownDeadline(reminder) else { return nil }
            // 已经过期就立刻触发（比如 app 关着的时候到点了），返回 date 让上层马上排一次
            return max(deadline, date)
        }

        var components = DateComponents()
        components.hour = reminder.hour
        components.minute = reminder.minute
        components.second = reminder.second

        // 「每 N 天」的搜索窗口要跟着 N 走：固定 370 天时，N > 370 永远找不到下一次，
        // 那条提醒就成了菜单上看着正常、却永远不响的死条（填个 400 天就会踩到）。
        // 下一次最多在 N 天内出现（对齐到锚点），再加几天余量兜住「跳过节假日」连跳
        // 「只一次」只可能在指定那一天响，逐天循环没意义 —— 直接算那一个时刻，
        // 过去了就返回 nil（于是它再也不会排程，这就是「一次性」）
        if case .once = reminder.repeatRule {
            // 写全名：这里的 `date` 是参数，会把静态方法遮住
            guard let target = Self.date(
                onDay: reminder.anchorDay,
                hour: reminder.hour,
                minute: reminder.minute,
                second: reminder.second,
                calendar: calendar
            ), target > date else { return nil }
            if reminder.skipHolidays,
               MarketCalendar.isRestDay(target, holidays: holidays, makeupWorkdays: makeupWorkdays, calendar: calendar) {
                return nil
            }
            return target
        }

        var horizon = 370
        if case .everyDays(let interval) = reminder.repeatRule {
            horizon = max(horizon, max(1, interval) + 7)
        }

        for offset in 0...horizon {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            var dayComponents = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            guard let year = dayComponents.year, let month = dayComponents.month, let dayOfMonth = dayComponents.day else { continue }

            switch reminder.repeatRule {
            case .weekly(let weekday) where dayComponents.weekday != weekday:
                continue
            case .monthly(let expected) where dayOfMonth != expected:
                continue
            case .everyDays(let interval):
                guard let elapsed = daysBetween(reminder.anchorDay, and: day, calendar: calendar) else { break }
                if elapsed % max(1, interval) != 0 { continue }
            default:
                break
            }

            components.year = year
            components.month = month
            components.day = dayOfMonth
            guard let candidate = calendar.date(from: components), candidate > date else { continue }
            // 勾了「节假日不提醒」时，落在非交易日的那次直接跳到下一天再看
            if reminder.skipHolidays,
               MarketCalendar.isRestDay(candidate, holidays: holidays, makeupWorkdays: makeupWorkdays, calendar: calendar) {
                continue
            }
            return candidate
        }
        return nil
    }
}

/// 提醒的增删改查（存 UserDefaults）
@MainActor
final class ReminderStore {
    private static let key = "reminders"
    private let defaults: UserDefaults
    private(set) var reminders: [Reminder] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    /// 逐条解码：数组里某一条解不出来（类型不符、或是更高版本写出的新值）时
    /// **只丢那一条**，不能让整份列表归零 —— 归零之后任何一次 save() 都会把空表
    /// 写回 UserDefaults，用户其余提醒就永久没了（有测试钉住这条）。
    private struct LossyReminder: Decodable {
        let value: Reminder?
        init(from decoder: Decoder) throws {
            value = try? Reminder(from: decoder)
        }
    }

    func reload() {
        guard let data = defaults.data(forKey: Self.key) else {
            reminders = []      // 这个键本来就没有 = 用户没有提醒
            return
        }
        guard let decoded = try? JSONDecoder().decode([LossyReminder].self, from: data) else {
            // 连数组都解不出来（整个键被写坏）—— 保持内存里现有的，别清空。
            // 之后再存一次就会把好的那份写回去，相当于自愈
            return
        }
        reminders = decoded.compactMap(\.value)
    }

    func save() {
        // 编码失败时绝不能 set(nil)：那会把整个 key 删掉，等于清空所有提醒
        guard let data = try? JSONEncoder().encode(reminders) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func upsert(_ reminder: Reminder) {
        if let index = reminders.firstIndex(where: { $0.id == reminder.id }) {
            reminders[index] = reminder
        } else {
            reminders.append(reminder)
        }
        save()
    }

    func remove(id: UUID) {
        reminders.removeAll { $0.id == id }
        save()
    }

    func removeAll() {
        reminders.removeAll()
        save()
    }
}


extension Reminder {
    /// 容忍缺字段的解码：`second` / `skipHolidays` / `kind` / `methods` 都是后加的，
    /// 用编译器合成的 init(from:) 遇到旧数据会直接抛 keyNotFound，导致**已有提醒全被清空**。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            title: try container.decodeIfPresent(String.self, forKey: .title) ?? "提醒",
            body: try container.decodeIfPresent(String.self, forKey: .body) ?? "提醒",
            hour: try container.decodeIfPresent(Int.self, forKey: .hour) ?? 9,
            minute: try container.decodeIfPresent(Int.self, forKey: .minute) ?? 0,
            repeatRule: try container.decodeIfPresent(Repeat.self, forKey: .repeatRule) ?? .daily
        )
        // 旧数据没有 kind —— 一律当定时提醒，行为与升级前完全一致
        kind = try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .scheduled
        second = try container.decodeIfPresent(Int.self, forKey: .second) ?? 0
        skipHolidays = try container.decodeIfPresent(Bool.self, forKey: .skipHolidays) ?? false
        anchorDay = try container.decodeIfPresent(String.self, forKey: .anchorDay) ?? ""
        countdownSeconds = try container.decodeIfPresent(Int.self, forKey: .countdownSeconds) ?? 0
        countdownStartedAt = try container.decodeIfPresent(Date.self, forKey: .countdownStartedAt)
        repeatsCountdown = try container.decodeIfPresent(Bool.self, forKey: .repeatsCountdown) ?? false
        // 旧数据没有 methods —— 用默认的「两个都开」，也就是升级前那条路
        methods = try container.decodeIfPresent(Methods.self, forKey: .methods) ?? .default
    }
}
