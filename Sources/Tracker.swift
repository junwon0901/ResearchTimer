import AppKit
import CoreGraphics

/// Every second, records the frontmost app (or, in a browser, the site).
/// Measurement rules:
///  - No keyboard or mouse input for the set time (default 2 min) means away; the whole gap since the last input does not count
///  - Nothing is counted while the screen is locked, the Mac sleeps, the display is off, or another user is active
///  - In browsers, only verified research sites count; an unreadable address does not count
///  - There is no manual time entry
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
    private var open = false          // whether the last segment in store.today is still open
    private var prevIdle: TimeInterval = 0
    private var paused = false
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

    /// Before quitting: close the open segment and save
    func finish() {
        let idleNow = Tracker.idleSeconds()
        if idleNow >= Store.minGap { store.addGap(start: Date().addingTimeInterval(-idleNow), end: Date()) }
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

    /// Seconds since the last keyboard, mouse or trackpad input (no permission needed)
    static func idleSeconds() -> TimeInterval {
        let anyInput = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// Like ActivityWatch, activity and away time are recorded separately and only combined
    /// when totals are computed: the app log keeps running while you are away, and input gaps
    /// of a minute or more are logged on their own. Changing the away threshold later
    /// therefore recalculates past days too, and no data is thrown away.
    @objc func tick() {
        let now = Date()
        defer {
            ticks += 1
            if ticks % 30 == 0 { store.save() }
            onTick?()
        }
        // If the timer stalled for a while (e.g. sleep), do not count the gap
        let prevTick = lastTick
        if let lt = prevTick, now.timeIntervalSince(lt) > 15 {
            // An input gap that was going on when the timer stopped would otherwise never be logged
            if prevIdle >= Store.minGap { store.addGap(start: lt.addingTimeInterval(-prevIdle), end: lt) }
            prevIdle = 0
            close(at: lt)
        }
        lastTick = now

        let key = Store.key(now)
        if key != store.todayKey {
            close(at: Calendar.current.startOfDay(for: now))
            store.rollOver(to: key)
        }

        if locked || asleep || sessionOff {
            if !paused {
                // Log the input gap that led up to the lock or sleep (e.g. the screen locked
                // itself after you left); without this it counted as research time
                paused = true
                let idleNow = Tracker.idleSeconds()
                if idleNow >= Store.minGap { store.addGap(start: now.addingTimeInterval(-idleNow), end: now) }
            }
            close(at: now)
            store.liveAwayStart = nil
            prevIdle = 0
            state = .paused(locked ? "화면 잠김" : (asleep ? "잠자기" : "다른 사용자"))
            return
        }

        paused = false

        // Input gaps: when input resumes after a minute or more, log the gap that just ended
        let idleFor = Tracker.idleSeconds()
        if prevIdle >= Store.minGap, idleFor < prevIdle, let pt = prevTick {
            store.addGap(start: pt.addingTimeInterval(-prevIdle), end: now.addingTimeInterval(-idleFor))
        }
        prevIdle = idleFor
        let lastInput = now.addingTimeInterval(-idleFor)
        store.liveAwayStart = idleFor >= Store.minGap ? lastInput : nil
        let away = idleFor >= Double(store.idleMinutes * 60)

        guard let app = NSWorkspace.shared.frontmostApplication else {
            close(at: now)
            state = away ? .idle(lastInput) : .other("알 수 없음")
            return
        }
        let bid = app.bundleIdentifier ?? "unknown"
        let name = app.localizedName ?? bid
        var domain: String?
        var pageTitle: String?
        if Browser.readsURL(bid) {
            let page = URLReader.shared.read(for: bid)
            domain = page?.host
            pageTitle = page?.title
            if urlPermissionDenied != URLReader.shared.denied { urlPermissionDenied = URLReader.shared.denied }
        }

        // Titles are only read and stored for apps and sites that count as research:
        // AI chats are judged by title; other research apps can be excluded by title words
        // (e.g. a VS Code window of a personal project).
        var title: String?
        let base = store.baseCategory(bundleID: bid, domain: domain)
        if base == .ai && store.rules.judgeAITitles {
            if Browser.readsURL(bid) {
                title = ChatTitle.clean(pageTitle)
            } else {
                // 1) Accessibility, if already allowed  2) window name (Screen Recording)
                // 3) the window's header strip, read only when it changes (not while away)
                let pid = app.processIdentifier
                title = ChatTitle.clean(WindowTitle.read(pid: pid))
                let front = FrontWindow.of(pid: pid)
                if title == nil { title = ChatTitle.clean(front?.title) }
                if title == nil, let front {
                    title = ChatTitle.clean(headerTitle(window: front.id, app: name, now: now, away: idleFor >= Store.minGap))
                }
            }
        } else if base != nil {
            if Browser.readsURL(bid) {
                title = pageTitle
            } else {
                let pid = app.processIdentifier
                title = WindowTitle.read(pid: pid) ?? FrontWindow.of(pid: pid)?.title
            }
            title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
            if title?.isEmpty == true { title = nil }
        }

        if open, let last = store.today.last, last.bundleID == bid, last.domain == domain, last.title == title {
            store.today[store.today.count - 1].end = now
        } else {
            close(at: now)
            store.today.append(Segment(start: now, end: now, bundleID: bid, appName: name, domain: domain, title: title))
            open = true
        }

        if away {
            state = .idle(lastInput)
            return
        }
        let seg = store.today[store.today.count - 1]
        if let c = store.category(of: seg) {
            state = .researching(c, store.shortLabel(of: seg))
        } else {
            state = .other(store.shortLabel(of: seg))
        }
    }

    // MARK: - Window header

    private var headerText: [CGWindowID: String] = [:]
    private var headerFingerprint: [CGWindowID: [UInt8]] = [:]
    private var textByFingerprint: [[UInt8]: String] = [:]
    private var lastProbe = Date.distantPast
    private var lastProbeWindow: CGWindowID?
    private var probing = false

    /// The chat title shown in a window's header. Checks the header at most every 5 seconds
    /// (and right away in a new window) by comparing a tiny thumbnail; text is read only
    /// when the thumbnail changed and was not seen before.
    private func headerTitle(window: CGWindowID, app: String, now: Date, away: Bool) -> String? {
        guard store.rules.readScreen, HeaderReader.supported else { return nil }
        if away { return headerText[window] }   // nobody is switching chats; don't read
        guard ScreenAccess.granted else {
            askScreenOnce()
            return nil
        }
        if !probing && (window != lastProbeWindow || now.timeIntervalSince(lastProbe) >= 5) {
            probe(window: window, app: app)
        }
        return headerText[window]
    }

    private func probe(window: CGWindowID, app: String) {
        probing = true
        let newWindow = window != lastProbeWindow
        lastProbe = Date()
        lastProbeWindow = window
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.probing = false }
            guard let snap = await HeaderReader.snapshot(windowID: window) else { return }
            if self.headerFingerprint[window] == snap.fingerprint { return }   // header unchanged
            self.headerFingerprint[window] = snap.fingerprint
            if let known = self.textByFingerprint[snap.fingerprint] {          // seen before: no reading
                self.headerText[window] = known
                return
            }
            let started = Date()
            let text = await HeaderReader.read(snap.image)
            self.store.logRead(kind: "screen", app: app, reason: newWindow ? "새 창" : "제목 줄 바뀜",
                               chars: text?.count ?? 0, ms: Int(Date().timeIntervalSince(started) * 1000),
                               research: nil)
            if self.textByFingerprint.count > 500 { self.textByFingerprint.removeAll() }
            if let text { self.textByFingerprint[snap.fingerprint] = text }
            self.headerText[window] = text
        }
    }

    /// Ask for Screen Recording the first time an AI window's title can't be read
    private func askScreenOnce() {
        guard !UserDefaults.standard.bool(forKey: "askedScreenRecording") else { return }
        UserDefaults.standard.set(true, forKey: "askedScreenRecording")
        ScreenAccess.request()
    }

    private func close(at t: Date) {
        guard open else { return }
        open = false
        guard let i = store.today.indices.last else { return }
        store.today[i].end = max(store.today[i].start, t)
        if store.today[i].duration < 0.5 { store.today.remove(at: i) }
    }
}

/// Reads the current tab's address via AppleScript. macOS asks for Automation permission once.
@MainActor
final class URLReader {
    static let shared = URLReader()
    private var scripts: [String: NSAppleScript] = [:]
    private(set) var denied = false

    /// The front tab's host and page title
    func read(for bid: String) -> (host: String?, title: String?)? {
        guard let script = script(for: bid) else { return nil }
        var err: NSDictionary?
        let out = script.executeAndReturnError(&err)
        if let err {
            if let n = err[NSAppleScript.errorNumber] as? Int, n == -1743 { denied = true }
            return nil
        }
        denied = false
        guard out.numberOfItems >= 1, let s = out.atIndex(1)?.stringValue, let url = URL(string: s) else { return nil }
        let title = out.numberOfItems >= 2 ? out.atIndex(2)?.stringValue : nil
        if url.isFileURL {
            return (url.pathExtension.lowercased() == "pdf" ? Browser.localPDF : nil, nil)
        }
        guard var h = url.host?.lowercased() else { return (nil, title) }
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return (h, title)
    }

    private func script(for bid: String) -> NSAppleScript? {
        if let s = scripts[bid] { return s }
        let src: String
        if Browser.safari.contains(bid) {
            src = "tell application id \"\(bid)\" to return {URL of front document, name of front document}"
        } else if Browser.chromium.contains(bid) {
            src = "tell application id \"\(bid)\" to return {URL of active tab of front window, title of active tab of front window}"
        } else {
            return nil
        }
        guard let s = NSAppleScript(source: src) else { return nil }
        scripts[bid] = s
        return s
    }
}
