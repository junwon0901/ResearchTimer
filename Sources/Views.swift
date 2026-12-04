import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Menu bar popover

struct PopoverView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker

    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }

    var body: some View {
        let s = store.summary(store.todayKey)
        let w = store.weekStatus()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                WeekPanel(week: w, today: s.research)
                StateLine(state: tracker.state)
                if store.pendingChats(store.today) > 0 {
                    Text("대화 주제 판단 중…").font(.caption).foregroundColor(.secondary)
                }
                if tracker.urlPermissionDenied { permissionBox }
                if !ScreenAccess.granted && s.otherItems.contains(where: { $0.label.hasSuffix("(대화 제목 확인 불가)") }) {
                    screenBox
                }
                TimelineBar(blocks: store.today.map {
                    TimeBlock(start: $0.start, end: $0.end,
                              color: store.category(of: $0)?.color ?? Color.gray.opacity(0.35))
                }, away: store.awayPeriods(store.todayKey))
                categories(s)
                if !s.researchItems.isEmpty { researchItems(s) }
                if !s.otherItems.isEmpty { otherItems(s) }
                WeekChart(week: w)
                Text(verbatim: "오늘 화면 읽기 \(store.screenReadsToday)번 · AI 판단 \(store.titleJudgmentsToday)번")
                    .font(.caption2).foregroundColor(.secondary)
                Divider()
                footer
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var permissionBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("브라우저 주소를 읽을 권한이 없어서 브라우저 시간은 연구로 세지 않고 있어요. 시스템 설정 › 개인정보 보호 및 보안 › 자동화에서 ResearchTimer를 허용해 주세요.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button("시스템 설정 열기") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
            }
            .font(.caption)
        }
        .padding(10)
        .background(Color.orange.opacity(0.15))
        .cornerRadius(8)
    }

    private var screenBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("AI 앱의 대화 제목을 읽지 못해서 앱에서 한 대화는 연구로 세지 않고 있어요. 시스템 설정 › 개인정보 보호 및 보안 › 화면 및 시스템 오디오 기록에서 ResearchTimer를 켠 뒤 앱을 다시 켜 주세요.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button("시스템 설정 열기") {
                if let url = ScreenAccess.settingsURL { NSWorkspace.shared.open(url) }
            }
            .font(.caption)
        }
        .padding(10)
        .background(Color.orange.opacity(0.15))
        .cornerRadius(8)
    }

    private func categories(_ s: Summary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Activity.allCases) { c in
                let t = s.byCategory[c] ?? 0
                HStack(spacing: 8) {
                    Circle().fill(c.color).frame(width: 8, height: 8)
                    Text(c.label).font(.callout)
                    Spacer()
                    Text(Fmt.long(t)).font(.callout).monospacedDigit()
                        .foregroundColor(t > 0 ? .primary : .secondary)
                }
            }
        }
    }

    private func researchItems(_ s: Summary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("연구한 곳").font(.caption).foregroundColor(.secondary)
            ForEach(s.researchItems.prefix(6)) { item in
                HStack(spacing: 8) {
                    Circle().fill(item.category?.color ?? .gray).frame(width: 6, height: 6)
                    Text(item.label).font(.callout).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(Fmt.long(item.seconds)).font(.callout).monospacedDigit().foregroundColor(.secondary)
                    if let title = item.chatTitle {
                        Button { store.setChat(title, research: false) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("이 대화는 연구 아님")
                    }
                }
            }
        }
    }

    private func otherItems(_ s: Summary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("연구로 안 센 시간 · \(Fmt.long(s.other))").font(.caption).foregroundColor(.secondary)
            ForEach(s.otherItems.prefix(5)) { item in
                HStack(spacing: 8) {
                    Circle().fill(Color.gray.opacity(0.5)).frame(width: 6, height: 6)
                    Text(item.label).font(.callout).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(Fmt.long(item.seconds)).font(.callout).monospacedDigit().foregroundColor(.secondary)
                    if let title = item.chatTitle {
                        Button { store.setChat(title, research: true) } label: { Image(systemName: "plus.circle") }
                            .buttonStyle(.borderless)
                            .help("이 대화는 연구")
                    } else if item.canAdd {
                        Menu {
                            ForEach(Activity.allCases) { c in
                                Button(c.label) { store.addRule(item, c) }
                            }
                        } label: {
                            Image(systemName: "plus.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("연구로 추가")
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("설정…") { app?.openSettings() }
            Button("CSV 내보내기") { app?.exportCSV() }
            Spacer()
            Button("종료") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }
}

struct StateLine: View {
    let state: Tracker.State

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text).font(.callout).lineLimit(1).truncationMode(.middle)
        }
    }

    private var color: Color {
        switch state {
        case .researching(let c, _): return c.color
        case .other: return .red
        case .idle, .paused, .starting: return .gray
        }
    }

    private var text: String {
        switch state {
        case .researching(let c, let l): return "측정 중 · \(c.label) · \(l)"
        case .other(let l): return "연구 아님 · \(l)"
        case .idle(let since): return "자리비움 · \(Fmt.time(since))부터 입력 없음"
        case .paused(let why): return "멈춤 · \(why)"
        case .starting: return "준비 중"
        }
    }
}

struct TimeBlock {
    let start: Date
    let end: Date
    let color: Color
}

/// Today as a horizontal bar: colored = research, gray = not research, empty = away
struct TimelineBar: View {
    let blocks: [TimeBlock]
    let away: [Gap]

    var body: some View {
        let cal = Calendar.current
        let now = Date()
        let day = cal.startOfDay(for: now)
        let firstHour = blocks.first.map { cal.component(.hour, from: $0.start) } ?? 9
        let startH = min(firstHour, 9)
        let endH = min(24, max(startH + 8, cal.component(.hour, from: now) + 1))
        let from = day.addingTimeInterval(Double(startH) * 3600)
        let span = Double(endH - startH) * 3600
        VStack(alignment: .leading, spacing: 4) {
            Text("오늘 타임라인").font(.caption).foregroundColor(.secondary)
            Canvas { ctx, size in
                let bg = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4)
                ctx.fill(bg, with: .color(Color.secondary.opacity(0.12)))
                for b in blocks {
                    let x0 = max(0, b.start.timeIntervalSince(from)) / span * size.width
                    let x1 = min(span, b.end.timeIntervalSince(from)) / span * size.width
                    if x1 <= x0 { continue }
                    let r = CGRect(x: x0, y: 0, width: max(1, x1 - x0), height: size.height)
                    ctx.fill(Path(r), with: .color(b.color))
                }
                // Away time is cut back out, so it shows as empty
                for g in away {
                    let x0 = max(0, g.start.timeIntervalSince(from)) / span * size.width
                    let x1 = min(span, g.end.timeIntervalSince(from)) / span * size.width
                    if x1 <= x0 { continue }
                    let r = CGRect(x: x0, y: 0, width: x1 - x0, height: size.height)
                    ctx.blendMode = .copy
                    ctx.fill(Path(r), with: .color(Color.secondary.opacity(0.12)))
                    ctx.blendMode = .normal
                }
            }
            .frame(height: 18)
            HStack {
                Text("\(startH)시")
                Spacer()
                Text("\((startH + endH) / 2)시")
                Spacer()
                Text("\(endH)시")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
    }
}

/// Weekly goal panel (default 80 h)
struct WeekPanel: View {
    let week: WeekStatus
    let today: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("이번 주").font(.caption).foregroundColor(.secondary)
                    Text(Fmt.long(week.total))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("오늘").font(.caption).foregroundColor(.secondary)
                    Text(Fmt.long(today)).font(.title3.weight(.semibold)).monospacedDigit()
                }
            }
            GoalBar(total: week.total, goal: week.goal)
            HStack {
                Text(verbatim: "\(Int(week.total / week.goal * 100))%")
                Spacer()
                Text(verbatim: "목표 \(Int(week.goal / 3600))시간")
            }
            .font(.caption2).foregroundColor(.secondary)
            Text(verbatim: message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var message: String {
        let goalH = Int(week.goal / 3600)
        if week.toGoal == 0 { return "이번 주 목표 \(goalH)시간 달성 🎉" }
        if week.firstWeek {
            return "\(week.firstDayLabel)요일부터 기록을 시작해서 이번 주는 목표 계산에서 빼요. 다음 주 월요일부터 \(goalH)시간을 셉니다."
        }
        let left = week.daysLeft
        // More than this per day is not a realistic plan; say so instead of showing an impossible number
        if week.goalPerDay > 16 * 3600 {
            return "목표까지 \(Fmt.long(week.toGoal)) 남았어요. 남은 \(left)일로는 하루 \(Fmt.hours(week.goalPerDay))이 필요해서 이번 주 안에는 어려워요."
        }
        let todayNote = left > 0 ? "오늘 포함 " : ""
        return "목표까지 \(Fmt.long(week.toGoal)) 남았어요. \(todayNote)남은 \(left)일 동안 하루 \(Fmt.hours(week.goalPerDay))씩이면 돼요."
    }
}

/// Progress toward the weekly goal; turns green once reached
struct GoalBar: View {
    let total: TimeInterval
    let goal: TimeInterval

    var body: some View {
        GeometryReader { geo in
            let frac = goal > 0 ? min(1, total / goal) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(total >= goal ? Color.green : Color.blue)
                    .frame(width: max(0, geo.size.width * frac))
            }
        }
        .frame(height: 10)
    }
}

/// Monday–Sunday bars; the dashed line is the target pace (weekly target ÷ 7)
struct WeekChart: View {
    let week: WeekStatus

    var body: some View {
        let pace = week.goal / 7
        let maxT = max(week.days.map(\.seconds).max() ?? 0, pace * 1.15, 3600)
        let h: CGFloat = 80
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "이번 주 · 점선은 하루 \(Fmt.hours(pace)) 페이스")
                .font(.caption).foregroundColor(.secondary)
            ZStack(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(week.days) { d in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color(d))
                            .frame(height: d.isFuture ? 0 : max(2, h * d.seconds / maxT))
                            .frame(maxWidth: .infinity)
                    }
                }
                Rectangle()
                    .fill(Color.clear)
                    .frame(height: 1)
                    .overlay(
                        Line().stroke(Color.primary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    )
                    .offset(y: -h * pace / maxT)
            }
            .frame(height: h, alignment: .bottom)
            HStack(spacing: 8) {
                ForEach(week.days) { d in
                    VStack(spacing: 1) {
                        Text(d.weekday).font(.caption2)
                            .foregroundColor(d.isToday ? .primary : .secondary)
                        Text(d.isFuture || d.seconds < 60 ? "–" : Fmt.clock(d.seconds))
                            .font(.system(size: 9)).monospacedDigit().foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func color(_ d: DayTotal) -> Color {
        if d.seconds < 60 { return Color.secondary.opacity(0.2) }
        if d.seconds >= week.goal / 7 { return .green }
        return d.isToday ? .blue : Color.blue.opacity(0.5)
    }
}

/// A horizontal line (for the dashed pace line)
struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Settings

struct RunningApp: Hashable {
    let id: String
    let name: String
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var newDomain = ""
    @State private var newDomainCat: Activity = .reading
    @State private var loginOn = SMAppService.mainApp.status == .enabled
    @State private var descriptionDraft = ""
    @State private var keywordsDraft = ""

    var body: some View {
        Form {
            Section("측정") {
                Stepper("자리비움: \(store.idleMinutes)분 동안 입력이 없으면 그 시간은 빼기",
                        value: $store.idleMinutes, in: 1...10)
                Text("바꾸면 지난 기록에도 바로 다시 계산돼요.").font(.caption).foregroundColor(.secondary)
                Stepper("주간 목표: \(store.weeklyGoal)시간", value: $store.weeklyGoal, in: 10...168, step: 5)
                Toggle("로그인할 때 자동으로 실행", isOn: $loginOn)
                    .onChange(of: loginOn) { on in setLogin(on) }
            }

            Section("AI 대화") {
                Toggle("대화마다 주제를 보고 연구인지 판단", isOn: $store.rules.judgeAITitles)
                Text(OnDeviceModel.statusText).font(.caption).foregroundColor(.secondary)
                Toggle("창 제목으로 모를 때 화면 맨 위 제목 줄 읽기", isOn: $store.rules.readScreen)
                Text("AI 앱 창의 맨 위 제목 줄만, 바뀌었을 때 Mac 안에서 글자로 읽어요. 캡처한 화면은 메모리에서 바로 버리고 저장하거나 보내지 않아요.")
                    .font(.caption).foregroundColor(.secondary)
                if !HeaderReader.supported {
                    Text("macOS 14 이상에서만 쓸 수 있어요.").font(.caption).foregroundColor(.secondary)
                } else if !ScreenAccess.granted {
                    HStack {
                        Text("화면 기록 권한이 필요해요. 켠 뒤 앱을 다시 실행해 주세요.").font(.caption)
                        Spacer()
                        Button("권한 열기") {
                            ScreenAccess.request()
                            if let url = ScreenAccess.settingsURL { NSWorkspace.shared.open(url) }
                        }
                    }
                }
                HStack {
                    Text(verbatim: "오늘 화면 읽기 \(store.screenReadsToday)번 · AI 판단 \(store.titleJudgmentsToday)번")
                        .font(.caption)
                    Spacer()
                    Button("기록 보기") {
                        if !FileManager.default.fileExists(atPath: store.readLogURL.path) {
                            FileManager.default.createFile(atPath: store.readLogURL.path, contents: nil)
                        }
                        NSWorkspace.shared.open(store.readLogURL)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("내 연구 (AI가 판단할 때 참고)").font(.callout)
                    TextField("", text: $descriptionDraft, axis: .vertical)
                        .lineLimit(2...5)
                    HStack {
                        Spacer()
                        Button("적용하고 다시 판단") {
                            store.rules.researchDescription = descriptionDraft
                            store.resetVerdicts()
                        }
                        .disabled(descriptionDraft == store.rules.researchDescription)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI 대화 제목이나 연구 앱·사이트의 창 제목에 들어 있으면 연구 아님 (쉼표로 구분, 예: 개인 프로젝트 이름)").font(.callout)
                    TextField("", text: $keywordsDraft)
                    HStack {
                        Spacer()
                        Button("적용") {
                            store.rules.nonResearchKeywords = keywordsDraft
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                        }
                        .disabled(keywordsDraft == store.rules.nonResearchKeywords.joined(separator: ", "))
                    }
                }
                if !store.rules.titleOverrides.isEmpty {
                    Text("직접 고친 대화").font(.callout)
                    ForEach(store.rules.titleOverrides.keys.sorted(), id: \.self) { key in
                        HStack {
                            Text(key).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(store.rules.titleOverrides[key] == true ? "연구" : "연구 아님")
                                .foregroundColor(.secondary)
                            Button { store.rules.titleOverrides[key] = nil } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .onAppear {
                descriptionDraft = store.rules.researchDescription
                keywordsDraft = store.rules.nonResearchKeywords.joined(separator: ", ")
            }

            Section("연구로 세는 앱") {
                ForEach(appIDs, id: \.self) { id in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.rules.appNames[id] ?? id)
                            Text(id).font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        categoryPicker(Binding(
                            get: { store.rules.apps[id] ?? .coding },
                            set: { store.rules.apps[id] = $0 }))
                        Button {
                            store.rules.apps[id] = nil
                            store.rules.appNames[id] = nil
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    }
                }
                Menu("실행 중인 앱 추가") {
                    ForEach(runningCandidates, id: \.self) { a in
                        Menu(a.name) {
                            ForEach(Activity.allCases) { c in
                                Button(c.label) {
                                    store.rules.apps[a.id] = c
                                    store.rules.appNames[a.id] = a.name
                                }
                            }
                        }
                    }
                }
                Text("브라우저(Safari, Chrome, Arc, Edge, Brave, Whale 등)는 앱이 아니라 아래 사이트 목록으로 판단해요.")
                    .font(.caption).foregroundColor(.secondary)
            }

            Section("연구로 세는 사이트") {
                ForEach(domainKeys, id: \.self) { d in
                    HStack {
                        Text(d)
                        Spacer()
                        categoryPicker(Binding(
                            get: { store.rules.domains[d] ?? .reading },
                            set: { store.rules.domains[d] = $0 }))
                        Button { store.rules.domains[d] = nil } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("예: arxiv.org", text: $newDomain)
                        .onSubmit(addDomain)
                    categoryPicker($newDomainCat)
                    Button("추가", action: addDomain)
                        .disabled(Self.normalize(newDomain).isEmpty)
                }
                Text("하위 도메인까지 포함해요. github.com 을 넣으면 gist.github.com 도 연구로 셉니다.")
                    .font(.caption).foregroundColor(.secondary)
            }

            Section {
                Button("기본 규칙으로 되돌리기") { store.rules = Rules.defaults }
                Text("기록 위치: \(store.dir.path)")
                    .font(.caption).foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 540, minHeight: 620)
    }

    private var appIDs: [String] {
        store.rules.apps.keys.sorted {
            (store.rules.appNames[$0] ?? $0).localizedCompare(store.rules.appNames[$1] ?? $1) == .orderedAscending
        }
    }

    private var domainKeys: [String] { store.rules.domains.keys.sorted() }

    private var runningCandidates: [RunningApp] {
        let me = Bundle.main.bundleIdentifier ?? ""
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { a -> RunningApp? in
                guard let id = a.bundleIdentifier else { return nil }
                return RunningApp(id: id, name: a.localizedName ?? id)
            }
            .filter { store.rules.apps[$0.id] == nil && !Browser.readsURL($0.id) && $0.id != me }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    private func categoryPicker(_ selection: Binding<Activity>) -> some View {
        Picker("", selection: selection) {
            ForEach(Activity.allCases) { c in Text(c.label).tag(c) }
        }
        .labelsHidden()
        .frame(width: 120)
    }

    private func addDomain() {
        let d = Self.normalize(newDomain)
        guard !d.isEmpty else { return }
        store.rules.domains[d] = newDomainCat
        newDomain = ""
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginOn = SMAppService.mainApp.status == .enabled
        }
    }

    /// "https://www.arxiv.org/abs/123" → "arxiv.org"
    static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let u = URL(string: t), u.scheme != nil, let h = u.host { t = h }
        if let slash = t.firstIndex(of: "/") { t = String(t[..<slash]) }
        if t.hasPrefix("www.") { t.removeFirst(4) }
        return t
    }
}
