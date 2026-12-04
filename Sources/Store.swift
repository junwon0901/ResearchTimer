import Foundation
import AppKit

/// A row in the summary: one app, or one site in a browser
struct Item: Identifiable {
    let id: String
    let label: String
    let bundleID: String
    let domain: String?
    let title: String?          // AI chat title, if any
    let category: Activity?
    var seconds: TimeInterval

    /// A browser whose address could not be read has nothing to attach a rule to
    var canAdd: Bool { (domain != nil || !Browser.readsURL(bundleID)) && !label.hasSuffix("(대화 제목 확인 불가)") }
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
    let daysLeft: Int                 // remaining days, including today
    let firstWeek: Bool               // tracking started partway through this week
    let firstDayLabel: String         // weekday tracking started, e.g. "토"
    var toGoal: TimeInterval { max(0, goal - total) }
    var goalPerDay: TimeInterval { daysLeft > 0 ? toGoal / Double(daysLeft) : toGoal }
}

/// Log storage: ~/Library/Application Support/ResearchTimer/days/YYYY-MM-DD.json
@MainActor
final class Store: ObservableObject {
    @Published var rules: Rules {
        didSet {
            guard rules != oldValue else { return }
            invalidate()
            saveRules()
        }
    }
    @Published var today: [Segment] = []
    @Published var idleMinutes: Int {
        didSet { UserDefaults.standard.set(idleMinutes, forKey: "idleMinutes") }
    }
    /// Weekly goal (hours)
    @Published var weeklyGoal: Int {
        didSet { UserDefaults.standard.set(weeklyGoal, forKey: "weeklyGoal") }
    }
    /// The day tracking started; the first week is partial
    let firstDay: Date

    private(set) var todayKey: String
    private var pastCache: [String: [Segment]] = [:]
    private var categoryCache: [String: Activity?] = [:]
    /// On-device model verdicts per chat title key (persisted in verdicts.json)
    private var verdicts: [String: Bool] = [:]
    private var inFlight: Set<String> = []
    /// Research totals of past days; they only change when rules or verdicts change
    private var totalCache: [String: TimeInterval] = [:]

    private func invalidate() {
        categoryCache.removeAll()
        totalCache.removeAll()
    }

    /// Research total for a day; past days are cached so the per-second menu bar update stays cheap
    func dayTotal(_ key: String) -> TimeInterval {
        if key == todayKey { return researchTotal(today) }
        if let t = totalCache[key] { return t }
        let t = researchTotal(segments(for: key))
        totalCache[key] = t
        return t
    }
    let dir: URL
    var daysDir: URL { dir.appendingPathComponent("days", isDirectory: true) }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResearchTimer", isDirectory: true)
        dir = base
        try? FileManager.default.createDirectory(at: base.appendingPathComponent("days", isDirectory: true),
                                                 withIntermediateDirectories: true)
        let d = UserDefaults.standard
        d.register(defaults: ["idleMinutes": 2, "weeklyGoal": 80])
        idleMinutes = d.integer(forKey: "idleMinutes")
        weeklyGoal = d.integer(forKey: "weeklyGoal")
        if let first = d.object(forKey: "firstDay") as? Date {
            firstDay = first
        } else {
            firstDay = Calendar.current.startOfDay(for: Date())
            d.set(firstDay, forKey: "firstDay")
        }
        rules = Store.loadRules(base) ?? Rules.defaults
        let key = Store.key(Date())
        todayKey = key
        today = Store.read(base, key)
        if let data = try? Data(contentsOf: base.appendingPathComponent("verdicts.json")),
           let v = try? JSONDecoder().decode([String: Bool].self, from: data) {
            verdicts = v
        }
        loadReadCounts()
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
        screenReadsToday = 0
        titleJudgmentsToday = 0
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

    /// Category from the app and site rules alone, before looking at chat titles
    func baseCategory(bundleID: String, domain: String?) -> Activity? {
        if Browser.readsURL(bundleID) {
            // Browsers are judged by site only; an unreadable address does not count
            return domain.flatMap { domainCategory($0) }
        }
        return rules.apps[bundleID]
    }

    func category(bundleID: String, domain: String?, title: String?) -> Activity? {
        let k = bundleID + "|" + (domain ?? "") + "|" + (title ?? "")
        if let hit = categoryCache[k] { return hit }
        var c = baseCategory(bundleID: bundleID, domain: domain)
        if c == .ai && rules.judgeAITitles && !isResearchChat(title) { c = nil }
        categoryCache[k] = c
        return c
    }

    func category(of s: Segment) -> Activity? { category(bundleID: s.bundleID, domain: s.domain, title: s.title) }

    // MARK: - AI chats

    /// Whether an AI chat counts as research. Strict: an unknown topic does not count
    /// until it is judged. Order: the user's correction, excluded words, the on-device
    /// model. Without the model, every titled chat that has no excluded word counts.
    private func isResearchChat(_ title: String?) -> Bool {
        guard let title else { return false }
        let key = ChatTitle.key(title)
        if let o = rules.titleOverrides[key] { return o }
        if rules.nonResearchKeywords.contains(where: { !$0.isEmpty && key.contains($0.lowercased()) }) { return false }
        guard OnDeviceModel.isAvailable else { return true }
        if let v = verdicts[key] { return v }
        judge(key: key, title: title)
        return false
    }

    private func judge(key: String, title: String) {
        guard !inFlight.contains(key) else { return }
        inFlight.insert(key)
        let description = rules.researchDescription
        Task { @MainActor [weak self] in
            let started = Date()
            let answer = await OnDeviceModel.isResearch(title: title, description: description)
            let v = answer ?? false
            guard let self else { return }
            self.logRead(kind: "title", app: "-", reason: "새 대화 제목", chars: title.count,
                         ms: Int(Date().timeIntervalSince(started) * 1000), research: answer)
            self.inFlight.remove(key)
            self.verdicts[key] = v
            self.saveVerdicts()
            self.invalidate()
            self.objectWillChange.send()
        }
    }

    private func saveVerdicts() {
        if let data = try? JSONEncoder().encode(verdicts) {
            try? data.write(to: dir.appendingPathComponent("verdicts.json"), options: .atomic)
        }
    }

    // MARK: - Read log

    /// Today's counts, shown in the popover and Settings
    @Published private(set) var screenReadsToday = 0
    @Published private(set) var titleJudgmentsToday = 0
    var readLogURL: URL { dir.appendingPathComponent("reads.log") }

    func logRead(kind: String, app: String, reason: String, chars: Int, ms: Int, research: Bool?) {
        let entry = ReadLogEntry(time: Date(), kind: kind, app: app, reason: reason,
                                 chars: chars, ms: ms, research: research)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard var line = try? enc.encode(entry) else { return }
        line.append(0x0A)
        if let h = try? FileHandle(forWritingTo: readLogURL) {
            h.seekToEndOfFile()
            h.write(line)
            try? h.close()
        } else {
            try? line.write(to: readLogURL)
        }
        if kind == "screen" { screenReadsToday += 1 } else { titleJudgmentsToday += 1 }
    }

    /// Count today's entries at launch
    private func loadReadCounts() {
        guard let text = try? String(contentsOf: readLogURL, encoding: .utf8) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let start = Calendar.current.startOfDay(for: Date())
        for line in text.split(separator: "\n").suffix(5000) {
            guard let e = try? dec.decode(ReadLogEntry.self, from: Data(line.utf8)), e.time >= start else { continue }
            if e.kind == "screen" { screenReadsToday += 1 } else { titleJudgmentsToday += 1 }
        }
    }

    /// After the research description changes, judge every chat again
    func resetVerdicts() {
        verdicts.removeAll()
        saveVerdicts()
        invalidate()
        objectWillChange.send()
    }

    /// The user's correction for one conversation
    func setChat(_ title: String, research: Bool?) {
        rules.titleOverrides[ChatTitle.key(title)] = research
    }

    func pendingChats(_ segs: [Segment]) -> Int {
        Set(segs.compactMap { $0.title }.map(ChatTitle.key).filter { inFlight.contains($0) }).count
    }

    /// The longest matching rule wins (scholar.google.com beats google.com)
    private func domainCategory(_ host: String) -> Activity? {
        var best: (len: Int, cat: Activity)?
        for (d, c) in rules.domains where host == d || host.hasSuffix("." + d) {
            if best == nil || d.count > best!.len { best = (d.count, c) }
        }
        return best?.cat
    }

    func label(of s: Segment) -> String {
        if let t = s.title { return t }
        if rules.judgeAITitles, baseCategory(bundleID: s.bundleID, domain: s.domain) == .ai {
            return "\(s.domain ?? s.appName) (대화 제목 확인 불가)"
        }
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
            let key = seg.bundleID + "|" + (seg.domain ?? "") + "|" + (seg.title ?? "")
            if items[key] == nil {
                items[key] = Item(id: key, label: label(of: seg), bundleID: seg.bundleID,
                                  domain: seg.domain, title: seg.title, category: c, seconds: 0)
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
            let t = future ? 0 : dayTotal(key)
            total += t
            if date >= todayStart { left += 1 }
            days.append(DayTotal(id: key, weekday: Store.weekdayFormatter.string(from: date),
                                 seconds: t, isToday: key == todayKey, isFuture: future))
        }
        let week = Store.thisWeek()
        return WeekStatus(days: days, total: total, goal: Double(weeklyGoal) * 3600, daysLeft: left,
                          firstWeek: firstDay > (week.first ?? firstDay),
                          firstDayLabel: Store.weekdayFormatter.string(from: firstDay))
    }

    // MARK: - Export

    func csv() -> String {
        var out = "\u{FEFF}date,start,end,seconds,category,app,bundle_id,domain,chat_title\n"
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
                           seg.appName, seg.bundleID, seg.domain ?? "", seg.title ?? ""]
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
