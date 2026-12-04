import Foundation
import AppKit

/// A row in the summary: one app, or one site in a browser
struct Item: Identifiable {
    let id: String
    let label: String
    let bundleID: String
    let domain: String?
    let category: Activity?
    var seconds: TimeInterval

    /// A browser whose address could not be read has nothing to attach a rule to
    var canAdd: Bool { domain != nil || !Browser.readsURL(bundleID) }
}

struct Summary {
    var byCategory: [Activity: TimeInterval] = [:]
    var research: TimeInterval = 0
    var other: TimeInterval = 0
    var researchItems: [Item] = []
    var otherItems: [Item] = []
}

struct DayTotal: Identifiable {
    let id: String
    let weekday: String
    let seconds: TimeInterval
    let isToday: Bool
    let isFuture: Bool
}

/// Progress for the current week (starting Monday)
struct WeekStatus {
    let days: [DayTotal]
    let total: TimeInterval
    let goal: TimeInterval
    let minimum: TimeInterval
    let daysLeft: Int                 // remaining days, including today
    var toGoal: TimeInterval { max(0, goal - total) }
    var toMinimum: TimeInterval { max(0, minimum - total) }
    var goalPerDay: TimeInterval { daysLeft > 0 ? toGoal / Double(daysLeft) : toGoal }
    var minimumPerDay: TimeInterval { daysLeft > 0 ? toMinimum / Double(daysLeft) : toMinimum }
}

/// Log storage: ~/Library/Application Support/ResearchTimer/days/YYYY-MM-DD.json
@MainActor
final class Store: ObservableObject {
    @Published var rules: Rules {
        didSet {
            guard rules != oldValue else { return }
            categoryCache.removeAll()
            saveRules()
        }
    }
    @Published var today: [Segment] = []
    @Published var idleMinutes: Int {
        didSet { UserDefaults.standard.set(idleMinutes, forKey: "idleMinutes") }
    }
    /// Weekly target / weekly minimum (hours)
    @Published var weeklyGoal: Int {
        didSet { UserDefaults.standard.set(weeklyGoal, forKey: "weeklyGoal") }
    }
    @Published var weeklyMinimum: Int {
        didSet { UserDefaults.standard.set(weeklyMinimum, forKey: "weeklyMinimum") }
    }

    private(set) var todayKey: String
    private var pastCache: [String: [Segment]] = [:]
    private var categoryCache: [String: Activity?] = [:]
    let dir: URL
    var daysDir: URL { dir.appendingPathComponent("days", isDirectory: true) }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResearchTimer", isDirectory: true)
        dir = base
        try? FileManager.default.createDirectory(at: base.appendingPathComponent("days", isDirectory: true),
                                                 withIntermediateDirectories: true)
        let d = UserDefaults.standard
        d.register(defaults: ["idleMinutes": 2, "weeklyGoal": 100, "weeklyMinimum": 80])
        idleMinutes = d.integer(forKey: "idleMinutes")
        weeklyGoal = d.integer(forKey: "weeklyGoal")
        weeklyMinimum = d.integer(forKey: "weeklyMinimum")
        rules = Store.loadRules(base) ?? Rules.defaults
        let key = Store.key(Date())
        todayKey = key
        today = Store.read(base, key)
    }

    // MARK: - Dates

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "E"
        return f
    }()

    static func key(_ d: Date) -> String { keyFormatter.string(from: d) }

    // MARK: - Files

    private static func read(_ dir: URL, _ key: String) -> [Segment] {
        let url = dir.appendingPathComponent("days/\(key).json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return (try? dec.decode([Segment].self, from: data)) ?? []
    }

    func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        guard let data = try? enc.encode(today) else { return }
        try? data.write(to: daysDir.appendingPathComponent("\(todayKey).json"), options: .atomic)
    }

    /// After midnight, close today's log and start a new day
    func rollOver(to key: String) {
        save()
        pastCache[todayKey] = today
        todayKey = key
        today = Store.read(dir, key)
    }

    func segments(for key: String) -> [Segment] {
        if key == todayKey { return today }
        if let s = pastCache[key] { return s }
        let s = Store.read(dir, key)
        pastCache[key] = s
        return s
    }

    private static func loadRules(_ dir: URL) -> Rules? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("rules.json")) else { return nil }
        return try? JSONDecoder().decode(Rules.self, from: data)
    }

    private func saveRules() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(rules) {
            try? data.write(to: dir.appendingPathComponent("rules.json"), options: .atomic)
        }
    }

    /// Once the user is confirmed away, remove time already counted since the last input
    func trim(after cutoff: Date) {
        var changed = false
        for i in today.indices where today[i].end > cutoff {
            today[i].end = max(today[i].start, cutoff)
            changed = true
        }
        if changed { today.removeAll { $0.duration < 0.5 } }
    }

    // MARK: - Classification

    func category(bundleID: String, domain: String?) -> Activity? {
        let k = bundleID + "|" + (domain ?? "")
        if let hit = categoryCache[k] { return hit }
        let c: Activity?
        if Browser.readsURL(bundleID) {
            // Browsers are judged by site only; an unreadable address does not count
            c = domain.flatMap { domainCategory($0) }
        } else {
            c = rules.apps[bundleID]
        }
        categoryCache[k] = c
        return c
    }

    func category(of s: Segment) -> Activity? { category(bundleID: s.bundleID, domain: s.domain) }

    /// The longest matching rule wins (scholar.google.com beats google.com)
    private func domainCategory(_ host: String) -> Activity? {
        var best: (len: Int, cat: Activity)?
        for (d, c) in rules.domains where host == d || host.hasSuffix("." + d) {
            if best == nil || d.count > best!.len { best = (d.count, c) }
        }
        return best?.cat
    }

    func label(of s: Segment) -> String {
        if let d = s.domain { return d }
        if Browser.readsURL(s.bundleID) { return "\(s.appName) (주소 확인 불가)" }
        return s.appName
    }

    func addRule(_ item: Item, _ c: Activity) {
        if let d = item.domain {
            rules.domains[d] = c
        } else {
            rules.apps[item.bundleID] = c
            rules.appNames[item.bundleID] = item.label
        }
    }

    // MARK: - Totals

    func summary(_ segs: [Segment]) -> Summary {
        var s = Summary()
        var items: [String: Item] = [:]
        for seg in segs {
            let c = category(of: seg)
            let d = seg.duration
            if let c {
                s.byCategory[c, default: 0] += d
                s.research += d
            } else {
                s.other += d
            }
            let key = seg.bundleID + "|" + (seg.domain ?? "")
            if items[key] == nil {
                items[key] = Item(id: key, label: label(of: seg), bundleID: seg.bundleID,
                                  domain: seg.domain, category: c, seconds: 0)
            }
            items[key]!.seconds += d
        }
        let sorted = items.values.sorted { $0.seconds > $1.seconds }
        let me = Bundle.main.bundleIdentifier ?? ""
        s.researchItems = sorted.filter { $0.category != nil && $0.seconds >= 60 }
        s.otherItems = sorted.filter { $0.category == nil && $0.seconds >= 60 && $0.bundleID != me }
        return s
    }

    func researchTotal(_ segs: [Segment]) -> TimeInterval {
        segs.reduce(0.0) { $0 + (category(of: $1) != nil ? $1.duration : 0) }
    }

    /// The seven days of the current week, starting Monday
    static func thisWeek(_ now: Date = Date()) -> [Date] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        return (0..<7).map { cal.date(byAdding: .day, value: $0, to: start) ?? start }
    }

    func weekStatus() -> WeekStatus {
        let todayStart = Calendar.current.startOfDay(for: Date())
        var days: [DayTotal] = []
        var total: TimeInterval = 0
        var left = 0
        for date in Store.thisWeek() {
            let key = Store.key(date)
            let future = date > todayStart
            let t = future ? 0 : researchTotal(segments(for: key))
            total += t
            if date >= todayStart { left += 1 }
            days.append(DayTotal(id: key, weekday: Store.weekdayFormatter.string(from: date),
                                 seconds: t, isToday: key == todayKey, isFuture: future))
        }
        return WeekStatus(days: days, total: total, goal: Double(weeklyGoal) * 3600,
                          minimum: Double(weeklyMinimum) * 3600, daysLeft: left)
    }

    // MARK: - Export

    func csv() -> String {
        var out = "\u{FEFF}date,start,end,seconds,category,app,bundle_id,domain\n"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: daysDir.path)) ?? []
        var keys = Set(files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) })
        keys.insert(todayKey)
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "en_US_POSIX")
        tf.dateFormat = "HH:mm:ss"
        for key in keys.sorted() {
            for seg in segments(for: key) where seg.duration >= 1 {
                let row = [key, tf.string(from: seg.start), tf.string(from: seg.end),
                           String(Int(seg.duration.rounded())), category(of: seg)?.rawValue ?? "none",
                           seg.appName, seg.bundleID, seg.domain ?? ""]
                out += row.map(Store.csvField).joined(separator: ",") + "\n"
            }
        }
        return out
    }

    private static func csvField(_ s: String) -> String {
        guard s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
