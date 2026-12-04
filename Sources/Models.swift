import SwiftUI

/// Kinds of activity that count as research
enum Activity: String, Codable, CaseIterable, Identifiable {
    case coding, reading, writing, ai

    var id: String { rawValue }

    var label: String {
        switch self {
        case .coding: return "코딩·실험"
        case .reading: return "논문 읽기"
        case .writing: return "논문 쓰기"
        case .ai: return "AI 도구"
        }
    }

    var color: Color {
        switch self {
        case .coding: return .blue
        case .reading: return .green
        case .writing: return .orange
        case .ai: return .purple
        }
    }
}

/// One uninterrupted stretch in the same app (or, in a browser, the same site).
/// The category is not stored; it is computed from the current rules whenever it is shown,
/// so editing the rules immediately updates past logs as well.
struct Segment: Codable {
    var start: Date
    var end: Date
    var bundleID: String
    var appName: String
    var domain: String?
    var title: String?    // window/page title, only recorded for research apps and sites (AI: the chat title)

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// Rules that decide what counts as research
struct Rules: Codable, Equatable {
    var apps: [String: Activity]      // bundle ID → activity
    var appNames: [String: String]    // bundle ID → display name
    var domains: [String: Activity]   // domain (including subdomains) → activity
    /// AI chats: judge each conversation by its title instead of counting all AI time
    var judgeAITitles = true
    /// What the user's research is about; given to the on-device model
    var researchDescription = Rules.defaultDescription
    /// Titles containing any of these words are never research (AI chats and research apps' windows)
    var nonResearchKeywords = Rules.defaultKeywords
    /// Per-conversation corrections by the user (title key → research or not)
    var titleOverrides: [String: Bool] = [:]
    /// When an AI app's window title says nothing, read the chat title off the window's header
    var readScreen = true

    static let defaultDescription = "로봇·머신러닝 연구. 로봇 조작, 시연 데이터, 멀티모달 모델 관련 논문 읽기와 쓰기, 실험 설계와 분석, 연구용 코드, 연구 발표 준비."
    /// Titles with these words never count: chats about these topics, and windows or pages of
    /// these projects in research apps (this app itself is a personal tool, not research)
    static let defaultKeywords = ["게임", "공략", "보스", "영화", "드라마", "웹툰", "여행", "맛집", "쇼핑", "심리테스트", "운세", "ResearchTimer"]

    static var defaults: Rules {
        let apps: [(String, String, Activity)] = [
            ("com.microsoft.VSCode", "Visual Studio Code", .coding),
            ("com.todesktop.230313mzl4w4u92", "Cursor", .coding),
            ("com.apple.dt.Xcode", "Xcode", .coding),
            ("com.apple.Terminal", "터미널", .coding),
            ("com.googlecode.iterm2", "iTerm2", .coding),
            ("dev.warp.Warp-Stable", "Warp", .coding),
            ("com.mitchellh.ghostty", "Ghostty", .coding),
            ("com.jetbrains.pycharm", "PyCharm", .coding),
            ("com.jetbrains.pycharm.ce", "PyCharm CE", .coding),
            ("dev.zed.Zed", "Zed", .coding),
            ("com.sublimetext.4", "Sublime Text", .coding),
            ("com.apple.Preview", "미리보기", .reading),
            ("net.sourceforge.skim-app.skim", "Skim", .reading),
            ("com.readdle.PDFExpert-Mac", "PDF Expert", .reading),
            ("org.zotero.zotero", "Zotero", .reading),
            ("com.adobe.Reader", "Adobe Acrobat Reader", .reading),
            ("com.adobe.Acrobat.Pro", "Adobe Acrobat", .reading),
            ("com.microsoft.Word", "Microsoft Word", .writing),
            ("com.microsoft.Powerpoint", "PowerPoint", .writing),
            ("com.apple.iWork.Pages", "Pages", .writing),
            ("com.apple.iWork.Keynote", "Keynote", .writing),
            ("notion.id", "Notion", .writing),
            ("md.obsidian", "Obsidian", .writing),
            ("com.anthropic.claudefordesktop", "Claude", .ai),
            ("com.openai.chat", "ChatGPT", .ai),
            ("com.openai.codex", "ChatGPT", .ai),
        ]
        let domains: [(String, Activity)] = [
            // Reading papers
            ("arxiv.org", .reading), ("alphaxiv.org", .reading), ("scholar.google.com", .reading),
            ("scholar.google.co.kr", .reading), ("semanticscholar.org", .reading), ("openreview.net", .reading),
            ("paperswithcode.com", .reading), ("ieeexplore.ieee.org", .reading), ("dl.acm.org", .reading),
            ("sciencedirect.com", .reading), ("springer.com", .reading), ("nature.com", .reading),
            ("science.org", .reading), ("proceedings.mlr.press", .reading), ("proceedings.neurips.cc", .reading),
            ("openaccess.thecvf.com", .reading), ("researchgate.net", .reading), ("roboticsproceedings.org", .reading),
            ("dbpia.co.kr", .reading), ("riss.kr", .reading), ("library.korea.ac.kr", .reading),
            (Browser.localPDF, .reading),
            // Coding & experiments
            ("github.com", .coding), ("gitlab.com", .coding), ("huggingface.co", .coding),
            ("colab.research.google.com", .coding), ("kaggle.com", .coding), ("stackoverflow.com", .coding),
            ("pytorch.org", .coding), ("docs.python.org", .coding), ("numpy.org", .coding),
            ("readthedocs.io", .coding), ("wandb.ai", .coding), ("ros.org", .coding),
            ("mujoco.org", .coding), ("isaac-sim.github.io", .coding),
            // Writing
            ("overleaf.com", .writing), ("docs.google.com", .writing), ("notion.so", .writing),
            // AI tools
            ("claude.ai", .ai), ("chatgpt.com", .ai), ("chat.openai.com", .ai),
            ("gemini.google.com", .ai), ("perplexity.ai", .ai),
        ]
        var r = Rules(apps: [:], appNames: [:], domains: [:])
        for (id, name, c) in apps { r.apps[id] = c; r.appNames[id] = name }
        for (d, c) in domains { r.domains[d] = c }
        return r
    }
}

extension Rules {
    /// Older rules.json files lack the newer fields; fall back to defaults for them
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apps = try c.decode([String: Activity].self, forKey: .apps)
        appNames = try c.decodeIfPresent([String: String].self, forKey: .appNames) ?? [:]
        domains = try c.decode([String: Activity].self, forKey: .domains)
        judgeAITitles = try c.decodeIfPresent(Bool.self, forKey: .judgeAITitles) ?? true
        researchDescription = try c.decodeIfPresent(String.self, forKey: .researchDescription) ?? Rules.defaultDescription
        nonResearchKeywords = try c.decodeIfPresent([String].self, forKey: .nonResearchKeywords) ?? Rules.defaultKeywords
        titleOverrides = try c.decodeIfPresent([String: Bool].self, forKey: .titleOverrides) ?? [:]
        readScreen = try c.decodeIfPresent(Bool.self, forKey: .readScreen) ?? true
    }
}

/// Browsers whose current address can be read (via AppleScript)
enum Browser {
    static let safari: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.brave.Browser", "com.microsoft.edgemac",
        "company.thebrowser.Browser", "com.naver.Whale", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]
    /// Local PDF files opened in a browser are logged under this "site" name
    static let localPDF = "로컬 PDF 파일"
    static func readsURL(_ id: String) -> Bool { safari.contains(id) || chromium.contains(id) }
}

enum Fmt {
    /// Long duration, e.g. "3시간 42분" / "42분"
    static func long(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        if m >= 60 { return "\(m / 60)시간 \(m % 60)분" }
        return "\(m)분"
    }

    /// Menu bar clock, e.g. "3:42"
    static func clock(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        return String(format: "%d:%02d", m / 60, m % 60)
    }

    /// Hours needed per day, e.g. "11.9시간" / "45분"
    static func hours(_ t: TimeInterval) -> String {
        if t < 3600 { return "\(Int(t) / 60)분" }
        return String(format: "%.1f시간", t / 3600)
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}
