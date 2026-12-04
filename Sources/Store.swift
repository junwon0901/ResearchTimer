import Foundation
import AppKit

/// A row in the summary: one app, one site, or one AI chat
struct Item: Identifiable {
    let id: String
    let label: String
    let bundleID: String
    let domain: String?
    let chatTitle: String?      // set for AI chats: they are corrected per conversation
    let category: Activity?
    let canAdd: Bool            // an app/site rule could make this research
    var seconds: TimeInterval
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

/// A stretch without keyboard or mouse input (at least `Store.minGap` long)
struct Gap: Codable {
    var start: Date
    var end: Date
}

/// One day on disk: what was in front (raw, also while away) and when there was no input
struct DayLog: Codable {
    var segments: [Segment] = []
    var gaps: [Gap] = []
}

/// Log storage: ~/Library/Application Support/ResearchTimer/days/YYYY-MM-DD.json
///
/// As in ActivityWatch, the app log and the away log are kept apart and combined only when
/// totals are computed (time in front of an app minus input gaps at least as long as the
/// away threshold). Changing the threshold therefore also recalculates past days.
@MainActor
final class Store: ObservableObject {
    /// Shortest input gap that is logged; the away threshold can't be set below it
    static let minGap: TimeInterval = 60

    @Published var rules: Rules {
        didSet {
            guard rules != oldValue else { return }
            invalidate()
            saveRules()
        }
    }
    @Published var today: [Segment] = []
    @Published private(set) var todayGaps: [Gap] = []
    /// Start of the input gap going on right now (set by the tracker), if any
    var liveAwayStart: Date?
    @Published var idleMinutes: Int {
        didSet {
            UserDefaults.standard.set(idleMinutes, forKey: "idleMinutes")
            invalidate()
        }
    }
    /// Weekly goal (hours)
    @Published var weeklyGoal: Int {
        didSet { UserDefaults.standard.set(weeklyGoal, forKey: "weeklyGoal") }
    }
    /// The day tracking started; the first week is partial
    let firstDay: Date

    private(set) var todayKey: String
    private var pastCache: [String: DayLog] = [:]
    private var categoryCache: [String: Activity?] = [:]
    /// On-device model verdicts per chat title key (persisted in verdicts.json)
    private var verdicts: [String: Bool] = [:]
    private var inFlight: Set<String> = []
    /// Research totals of past days; they only change when rules, verdicts or the threshold change
    private var totalCache: [String: TimeInterval] = [:]

    private func invalidate() {
        categoryCache.removeAll()
        totalCache.removeAll()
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
        idleMinutes = max(1, d.integer(forKey: "idleMinutes"))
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
        let log = Store.read(base, key)
        today = log.segments
        todayGaps = log.gaps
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

    private static func read(_ dir: URL, _ key: String) -> DayLog {
        let url = dir.appendingPathComponent("days/\(key).json")
        guard let data = try? Data(contentsOf: url) else { return DayLog() }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        if let log = try? dec.decode(DayLog.self, from: data) { return log }
        // Files from before 1.4 hold only the segments (away time was already cut out)
        return DayLog(segments: (try? dec.decode([Segment].self, from: data)) ?? [], gaps: [])
    }

    func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        guard let data = try? enc.encode(DayLog(segments: today, gaps: todayGaps)) else { return }
        try? data.write(to: daysDir.appendingPathComponent("\(todayKey).json"), options: .atomic)
    }

    /// After midnight, close today's log and start a new day
    func rollOver(to key: String) {
        save()
        pastCache[todayKey] = DayLog(segments: today, gaps: todayGaps)
        todayKey = key
        let log = Store.read(dir, key)
        today = log.segments
        todayGaps = log.gaps
        screenReadsToday = 0
        titleJudgmentsToday = 0
    }

    private func dayLog(_ key: String) -> DayLog {
        if key == todayKey { return DayLog(segments: today, gaps: todayGaps) }
        if let l = pastCache[key] { return l }
        let l = Store.read(dir, key)
        pastCache[key] = l
        return l
    }

    func segments(for key: String) -> [Segment] { dayLog(key).segments }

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

    // MARK: - Away time

    func addGap(start: Date, end: Date) {
        guard end.timeIntervalSince(start) >= Store.minGap else { return }
        todayGaps.append(Gap(start: start, end: end))
    }

    /// Input gaps at least as long as the away threshold; for today also the one going on now
    func awayPeriods(_ key: String) -> [Gap] {
        let threshold = Double(idleMinutes * 60)
        var gaps = dayLog(key).gaps.filter { $0.end.timeIntervalSince($0.start) >= threshold }
        if key == todayKey, let s = liveAwayStart, Date().timeIntervalSince(s) >= threshold {
            gaps.append(Gap(start: s, end: Date()))
        }
        // Merge overlaps so no stretch of away time is subtracted twice
        var merged: [Gap] = []
        for g in gaps.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, g.start <= last.end {
                merged[merged.count - 1].end = max(last.end, g.end)
            } else {
                merged.append(g)
            }
        }
        return merged
    }

    /// A segment's time minus any away time inside it
    func activeDuration(_ s: Segment, away: [Gap]) -> TimeInterval {
        var d = s.duration
        for g in away {
            let overlap = min(s.end, g.end).timeIntervalSince(max(s.start, g.start))
            if overlap > 0 { d -= overlap }
        }
        return max(0, d)
    }

    // MARK: - Classification

    /// Category from the app and site rules alone, before looking at titles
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
        if c == .ai && rules.judgeAITitles {
            if !isResearchChat(title) { c = nil }
        } else if c != nil, let title, hasExcludedWord(title) {
            // e.g. a VS Code window of a personal project, a GitHub page of a side project
            c = nil
        }
        categoryCache[k] = c
        return c
    }

    func category(of s: Segment) -> Activity? { category(bundleID: s.bundleID, domain: s.domain, title: s.title) }

    private func hasExcludedWord(_ title: String) -> Bool {
        let t = title.lowercased()
        return rules.nonResearchKeywords.contains { !$0.isEmpty && t.contains($0.lowercased()) }
    }

    private func isChat(_ s: Segment) -> Bool {
        rules.judgeAITitles && baseCategory(bundleID: s.bundleID, domain: s.domain) == .ai
    }

    // MARK: - AI chats

    /// Whether an AI chat counts as research. Strict: an unknown topic does not count
    /// until it is judged. Order: the user's correction, excluded words, the on-device
    /// model. Without the model, every titled chat that has no excluded word counts.
    private func isResearchChat(_ title: String?) -> Bool {
        guard let title else { return false }
        let key = ChatTitle.key(title)
        if let o = rules.titleOverrides[key] { return o }
        if hasExcludedWord(title) { return false }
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
        Set(segs.filter { isChat($0) }.compactMap { $0.title }.map(ChatTitle.key).filter { inFlight.contains($0) }).count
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
        if isChat(s) {
            return s.title ?? "\(s.domain ?? s.appName) (대화 제목 확인 불가)"
        }
        let place = s.domain ?? (Browser.readsURL(s.bundleID) ? "\(s.appName) (주소 확인 불가)" : s.appName)
        if baseCategory(bundleID: s.bundleID, domain: s.domain) != nil, let t = s.title, hasExcludedWord(t) {
            return "\(place) · \(t)"
        }
        return place
    }

    /// Short name for the status line: the app or site, without chat or window titles
    func shortLabel(of s: Segment) -> String {
        s.domain ?? s.appName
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

    func summary(_ key: String) -> Summary {
        let away = awayPeriods(key)
        var s = Summary()
        var items: [String: Item] = [:]
        for seg in segments(for: key) {
            let d = activeDuration(seg, away: away)
            guard d > 0 else { continue }
            let c = category(of: seg)
            if let c {
                s.byCategory[c, default: 0] += d
                s.research += d
            } else {
                s.other += d
            }
            let lbl = label(of: seg)
            let itemKey = seg.bundleID + "|" + lbl
            if items[itemKey] == nil {
                let chat = isChat(seg)
                let excluded = !chat && c == nil && baseCategory(bundleID: seg.bundleID, domain: seg.domain) != nil
                let canAdd = !chat && !excluded && (seg.domain != nil || !Browser.readsURL(seg.bundleID))
                items[itemKey] = Item(id: itemKey, label: lbl, bundleID: seg.bundleID, domain: seg.domain,
                                      chatTitle: chat ? seg.title : nil, category: c, canAdd: canAdd, seconds: 0)
            }
            items[itemKey]!.seconds += d
        }
        let sorted = items.values.sorted { $0.seconds > $1.seconds }
        let me = Bundle.main.bundleIdentifier ?? ""
        s.researchItems = sorted.filter { $0.category != nil && $0.seconds >= 60 }
        s.otherItems = sorted.filter { $0.category == nil && $0.seconds >= 60 && $0.bundleID != me }
        return s
    }

    /// Research total for a day; past days are cached so the per-second menu bar update stays cheap
    func dayTotal(_ key: String) -> TimeInterval {
        if key != todayKey, let t = totalCache[key] { return t }
        let away = awayPeriods(key)
        let t = segments(for: key).reduce(0.0) { sum, seg in
            category(of: seg) != nil ? sum + activeDuration(seg, away: away) : sum
        }
        if key != todayKey { totalCache[key] = t }
        return t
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

    /// One row per segment; active_seconds excludes away time under the current threshold
    func csv() -> String {
        var out = "\u{FEFF}date,start,end,seconds,active_seconds,category,app,bundle_id,domain,title\n"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: daysDir.path)) ?? []
        var keys = Set(files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) })
        keys.insert(todayKey)
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "en_US_POSIX")
        tf.dateFormat = "HH:mm:ss"
        for key in keys.sorted() {
            let away = awayPeriods(key)
            for seg in segments(for: key) where seg.duration >= 1 {
                let row = [key, tf.string(from: seg.start), tf.string(from: seg.end),
                           String(Int(seg.duration.rounded())),
                           String(Int(activeDuration(seg, away: away).rounded())),
                           category(of: seg)?.rawValue ?? "none",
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
