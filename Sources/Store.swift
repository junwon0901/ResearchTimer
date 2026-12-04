import Foundation
import AppKit

/// 화면에 보여줄 묶음 (앱 하나, 또는 브라우저의 사이트 하나)
struct Item: Identifiable {
    let id: String
    let label: String
    let bundleID: String
    let domain: String?
    let category: Activity?
    var seconds: TimeInterval

    /// 주소를 못 읽은 브라우저는 규칙을 붙일 대상이 없음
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
}

/// 기록 저장소: ~/Library/Application Support/ResearchTimer/days/YYYY-MM-DD.json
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
    @Published var goalHours: Int {
        didSet { UserDefaults.standard.set(goalHours, forKey: "goalHours") }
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
        d.register(defaults: ["idleMinutes": 2, "goalHours": 6])
        idleMinutes = d.integer(forKey: "idleMinutes")
        goalHours = d.integer(forKey: "goalHours")
        rules = Store.loadRules(base) ?? Rules.defaults
        let key = Store.key(Date())
        todayKey = key
        today = Store.read(base, key)
    }

    // MARK: - 날짜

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

    // MARK: - 파일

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

    /// 자정이 지나면 오늘 기록을 닫고 새 날로 넘어감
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

    /// 자리를 비운 게 확인되면, 마지막 입력 이후로 이미 센 시간을 되돌려 뺌
    func trim(after cutoff: Date) {
        var changed = false
        for i in today.indices where today[i].end > cutoff {
            today[i].end = max(today[i].start, cutoff)
            changed = true
        }
        if changed { today.removeAll { $0.duration < 0.5 } }
    }

    // MARK: - 분류

    func category(bundleID: String, domain: String?) -> Activity? {
        let k = bundleID + "|" + (domain ?? "")
        if let hit = categoryCache[k] { return hit }
        let c: Activity?
        if Browser.readsURL(bundleID) {
            // 브라우저는 사이트로만 판단. 주소를 못 읽으면 연구로 안 셈
            c = domain.flatMap { domainCategory($0) }
        } else {
            c = rules.apps[bundleID]
        }
        categoryCache[k] = c
        return c
    }

    func category(of s: Segment) -> Activity? { category(bundleID: s.bundleID, domain: s.domain) }

    /// 가장 길게 일치하는 규칙이 이김 (scholar.google.com 이 google.com 보다 우선)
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

    // MARK: - 집계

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

    func lastDays(_ n: Int) -> [DayTotal] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<n).reversed().map { back in
            let date = cal.date(byAdding: .day, value: -back, to: start) ?? start
            let key = Store.key(date)
            return DayTotal(id: key, weekday: Store.weekdayFormatter.string(from: date),
                            seconds: researchTotal(segments(for: key)), isToday: back == 0)
        }
    }

    // MARK: - 내보내기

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
