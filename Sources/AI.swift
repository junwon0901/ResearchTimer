import AppKit
import ApplicationServices
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device language model (Apple Intelligence, macOS 26+).
/// Used only to decide whether an AI chat title is research. Nothing leaves the Mac.
enum OnDeviceModel {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Human-readable status for Settings
    static var statusText: String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return "Mac 내장 AI(Apple Intelligence)로 대화 주제를 판단하고 있어요."
            }
            return "Apple Intelligence를 쓸 수 없어서 제외 단어로만 판단해요. 시스템 설정 › Apple Intelligence 및 Siri에서 켜면 대화 주제로 판단해요."
        }
        #endif
        return "이 Mac에서는 내장 AI를 쓸 수 없어서 제외 단어로만 판단해요 (macOS 26 이상 필요)."
    }

    /// Judge a chat from its title. true = research, false = not, nil = no answer
    static func isResearch(title: String, description: String) async -> Bool? {
        await ask("Judge only from the conversation's title.",
                  input: "Conversation title: \(title)", description: description)
    }

    private static func ask(_ how: String, input: String, description: String) async -> Bool? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let instructions = """
            You decide whether what the user is doing with an AI assistant is part of their research work. \
            Text may be in Korean or English. \(how)
            The user's research: \(description)
            Counts as research: reading or discussing papers, research ideas, experiments and their analysis, \
            code or data for the research, math and concepts needed for the research, writing papers, \
            preparing research presentations, and lab work.
            Does not count: games, entertainment, sports, shopping, travel, food, personal life, health, \
            personality tests, small talk, and building personal apps or productivity tools \
            (for example a time tracker) that are not themselves the research.
            Answer with exactly one word: YES or NO. If unsure, answer NO.
            """
            do {
                let session = LanguageModelSession(instructions: instructions)
                let response = try await session.respond(to: input)
                let answer = response.content.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                return answer.hasPrefix("YES")
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

/// Reads the title of an app's focused window through Accessibility.
/// The ChatGPT and Claude apps put the current conversation's title there.
enum WindowTitle {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt that sends the user to Accessibility settings
    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func read(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }
}

enum ChatTitle {
    /// Titles that only name the app or a blank chat say nothing about the topic
    private static let generic: Set<String> = [
        "", "claude", "chatgpt", "codex", "new chat", "새 채팅", "새로운 채팅", "gemini", "google gemini", "perplexity",
    ]

    /// Strips app suffixes ("… - Claude") and drops generic titles
    static func clean(_ raw: String?) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        for suffix in [" - Claude", " | Claude", " - ChatGPT", " | ChatGPT", " - Gemini", " | Gemini", " - Perplexity"] {
            if t.hasSuffix(suffix) { t = String(t.dropLast(suffix.count)) }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return generic.contains(t.lowercased()) ? nil : t
    }

    static func key(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
