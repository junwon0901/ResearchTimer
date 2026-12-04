import SwiftUI
import AppKit
import ServiceManagement

// MARK: - 메뉴바 팝오버

struct PopoverView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker

    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }

    var body: some View {
        let s = store.summary(store.today)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(s)
                StateLine(state: tracker.state)
                if tracker.urlPermissionDenied { permissionBox }
                TimelineBar(blocks: store.today.map {
                    TimeBlock(start: $0.start, end: $0.end,
                              color: store.category(of: $0)?.color ?? Color.gray.opacity(0.35))
                })
                categories(s)
                if !s.researchItems.isEmpty { researchItems(s) }
                if !s.otherItems.isEmpty { otherItems(s) }
                WeekChart(days: store.lastDays(7))
                Divider()
                footer
            }
            .padding(16)
        }
        .frame(width: 340, height: 620)
    }

    private func header(_ s: Summary) -> some View {
        let goal = Double(max(1, store.goalHours) * 3600)
        return VStack(alignment: .leading, spacing: 6) {
            Text("오늘 연구").font(.caption).foregroundColor(.secondary)
            Text(Fmt.long(s.research))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
            ProgressView(value: min(s.research, goal), total: goal).tint(.green)
            Text(verbatim: "목표 \(store.goalHours)시간 · \(Int(s.research / goal * 100))%")
                .font(.caption).foregroundColor(.secondary)
        }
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
                    if item.canAdd {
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

/// 오늘 하루를 가로 막대로: 색칠된 곳이 연구, 회색이 연구 아님, 빈 곳이 자리비움
struct TimelineBar: View {
    let blocks: [TimeBlock]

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

struct WeekChart: View {
    let days: [DayTotal]

    var body: some View {
        let maxT = max(days.map(\.seconds).max() ?? 0, 3600)
        VStack(alignment: .leading, spacing: 6) {
            Text("최근 7일").font(.caption).foregroundColor(.secondary)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days) { d in
                    VStack(spacing: 4) {
                        Text(d.seconds >= 60 ? Fmt.clock(d.seconds) : "–")
                            .font(.system(size: 9)).monospacedDigit().foregroundColor(.secondary)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(d.isToday ? Color.green : Color.green.opacity(0.45))
                            .frame(height: max(2, 70 * d.seconds / maxT))
                        Text(d.weekday).font(.caption2)
                            .foregroundColor(d.isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 104, alignment: .bottom)
        }
    }
}

// MARK: - 설정

struct RunningApp: Hashable {
    let id: String
    let name: String
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var newDomain = ""
    @State private var newDomainCat: Activity = .reading
    @State private var loginOn = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("측정") {
                Stepper("자리비움: \(store.idleMinutes)분 동안 입력이 없으면 그 시간은 빼기",
                        value: $store.idleMinutes, in: 1...10)
                Stepper("하루 목표: \(store.goalHours)시간", value: $store.goalHours, in: 1...16)
                Toggle("로그인할 때 자동으로 실행", isOn: $loginOn)
                    .onChange(of: loginOn) { on in setLogin(on) }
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
