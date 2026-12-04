import AppKit
import CoreGraphics

/// 1초마다 지금 앞에 떠 있는 앱(브라우저면 사이트)을 보고 기록한다.
/// 깐깐한 규칙:
///  - 키보드·마우스 입력이 설정한 시간(기본 2분) 동안 없으면 자리비움. 마지막 입력 이후로 이미 센 시간도 되돌려 뺀다
///  - 화면 잠금, 잠자기, 화면 꺼짐, 다른 사용자로 전환 중에는 세지 않는다
///  - 브라우저는 주소를 확인한 연구 사이트만 센다. 주소를 못 읽으면 세지 않는다
///  - 손으로 시간을 더하는 기능은 없다
@MainActor
final class Tracker: ObservableObject {
    enum State: Equatable {
        case starting
        case researching(Activity, String)
        case other(String)
        case idle(Date)
        case paused(String)
    }

    @Published private(set) var state: State = .starting
    @Published private(set) var urlPermissionDenied = false
    var onTick: (@MainActor () -> Void)?

    let store: Store
    private var timer: Timer?
    private var lastTick: Date?
    private var open = false          // store.today 의 마지막 구간이 아직 이어지는 중인지
    private var idle = false
    private var locked = false
    private var asleep = false
    private var sessionOff = false
    private var ticks = 0

    init(store: Store) {
        self.store = store
    }

    func start() {
        let t = Timer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            nc.addObserver(self, selector: #selector(systemNote(_:)), name: name, object: nil)
        }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(lockNote(_:)),
                        name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(lockNote(_:)),
                        name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        tick()
    }

    /// 종료 직전: 열려 있는 구간을 닫고 저장
    func finish() {
        close(at: Date())
        store.save()
    }

    @objc private func systemNote(_ n: Notification) {
        switch n.name {
        case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification: asleep = true
        case NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification: asleep = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionOff = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionOff = false
        default: break
        }
        tick()
        if asleep || sessionOff { store.save() }
    }

    @objc private func lockNote(_ n: Notification) {
        locked = n.name.rawValue == "com.apple.screenIsLocked"
        tick()
        if locked { store.save() }
    }

    /// 마지막 키보드·마우스·트랙패드 입력 후 지난 초 (권한 필요 없음)
    static func idleSeconds() -> TimeInterval {
        let anyInput = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    @objc func tick() {
        let now = Date()
        defer {
            ticks += 1
            if ticks % 30 == 0 { store.save() }
            onTick?()
        }
        // 타이머가 오래 멈춰 있었다면(잠자기 등) 그 사이는 세지 않음
        if let lt = lastTick, now.timeIntervalSince(lt) > 15 { close(at: lt) }
        lastTick = now

        let key = Store.key(now)
        if key != store.todayKey {
            close(at: Calendar.current.startOfDay(for: now))
            store.rollOver(to: key)
        }

        if locked || asleep || sessionOff {
            close(at: now)
            state = .paused(locked ? "화면 잠김" : (asleep ? "잠자기" : "다른 사용자"))
            return
        }

        let idleFor = Tracker.idleSeconds()
        if idleFor >= Double(store.idleMinutes * 60) {
            let lastInput = now.addingTimeInterval(-idleFor)
            if !idle {
                idle = true
                open = false
                store.trim(after: lastInput)
            }
            state = .idle(lastInput)
            return
        }
        idle = false

        guard let app = NSWorkspace.shared.frontmostApplication else {
            close(at: now)
            state = .other("알 수 없음")
            return
        }
        let bid = app.bundleIdentifier ?? "unknown"
        let name = app.localizedName ?? bid
        var domain: String?
        if Browser.readsURL(bid) {
            domain = URLReader.shared.host(for: bid)
            if urlPermissionDenied != URLReader.shared.denied { urlPermissionDenied = URLReader.shared.denied }
        }

        if open, let last = store.today.last, last.bundleID == bid, last.domain == domain {
            store.today[store.today.count - 1].end = now
        } else {
            close(at: now)
            store.today.append(Segment(start: now, end: now, bundleID: bid, appName: name, domain: domain))
            open = true
        }

        let seg = store.today[store.today.count - 1]
        if let c = store.category(of: seg) {
            state = .researching(c, store.label(of: seg))
        } else {
            state = .other(store.label(of: seg))
        }
    }

    private func close(at t: Date) {
        guard open else { return }
        open = false
        guard let i = store.today.indices.last else { return }
        store.today[i].end = max(store.today[i].start, t)
        if store.today[i].duration < 0.5 { store.today.remove(at: i) }
    }
}

/// AppleScript로 브라우저의 지금 탭 주소를 읽는다. 처음 한 번 "자동화" 권한을 물어본다.
@MainActor
final class URLReader {
    static let shared = URLReader()
    private var scripts: [String: NSAppleScript] = [:]
    private(set) var denied = false

    func host(for bid: String) -> String? {
        guard let script = script(for: bid) else { return nil }
        var err: NSDictionary?
        let out = script.executeAndReturnError(&err)
        if let err {
            if let n = err[NSAppleScript.errorNumber] as? Int, n == -1743 { denied = true }
            return nil
        }
        denied = false
        guard let s = out.stringValue, let url = URL(string: s) else { return nil }
        if url.isFileURL {
            return url.pathExtension.lowercased() == "pdf" ? Browser.localPDF : nil
        }
        guard var h = url.host?.lowercased() else { return nil }
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }

    private func script(for bid: String) -> NSAppleScript? {
        if let s = scripts[bid] { return s }
        let src: String
        if Browser.safari.contains(bid) {
            src = "tell application id \"\(bid)\" to return URL of front document"
        } else if Browser.chromium.contains(bid) {
            src = "tell application id \"\(bid)\" to return URL of active tab of front window"
        } else {
            return nil
        }
        guard let s = NSAppleScript(source: src) else { return nil }
        scripts[bid] = s
        return s
    }
}
