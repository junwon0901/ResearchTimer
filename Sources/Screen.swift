import AppKit
import ScreenCaptureKit
import Vision

/// Screen Recording permission. With it, window titles of other apps are readable
/// (CGWindowList) and a window's text can be read when its title says nothing.
enum ScreenAccess {
    static var granted: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the macOS prompt; macOS applies a new grant after the app restarts
    static func request() { _ = CGRequestScreenCaptureAccess() }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
}

/// The frontmost on-screen window of an app, from the window server (front to back order)
struct FrontWindow {
    let id: CGWindowID
    let title: String?   // nil without Screen Recording permission

    static func of(pid: pid_t) -> FrontWindow? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let n = w[kCGWindowNumber as String] as? Int else { continue }
            return FrontWindow(id: CGWindowID(n), title: w[kCGWindowName as String] as? String)
        }
        return nil
    }
}

/// Reads the chat title off the top strip of an AI app's window, where the
/// Claude and ChatGPT apps show the current project / conversation.
/// The picture lives only in memory: it is fingerprinted, read on-device (Vision) when it
/// changed, and released right away. It is never written to disk or sent anywhere.
enum HeaderReader {
    static var supported: Bool {
        if #available(macOS 14.0, *) { return true }
        return false
    }

    /// Points from the top of the window that hold the title bar and the chat header
    static let stripHeight: CGFloat = 80

    struct Snapshot {
        let fingerprint: [UInt8]
        let image: CGImage
    }

    static func snapshot(windowID: CGWindowID) async -> Snapshot? {
        guard #available(macOS 14.0, *) else { return nil }
        guard let image = await capture(windowID: windowID) else { return nil }
        return Snapshot(fingerprint: fingerprint(image), image: image)
    }

    @available(macOS 14.0, *)
    private static func capture(windowID: CGWindowID) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = max(1, Int(window.frame.width * 2))
            config.height = max(1, Int(window.frame.height * 2))
            config.showsCursor = false
            let full = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            // Keep only the top strip (image coordinates start at the top-left)
            let h = min(full.height, Int(stripHeight * 2))
            return full.cropping(to: CGRect(x: 0, y: 0, width: full.width, height: h))
        } catch {
            return nil
        }
    }

    /// A coarse 64×6 grayscale thumbnail: equal fingerprints mean the header did not change
    private static func fingerprint(_ image: CGImage) -> [UInt8] {
        let w = 64, h = 6
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return pixels.map { $0 >> 4 }   // ignore tiny anti-aliasing differences
    }

    /// The header's text as one line, without button labels
    static func read(_ image: CGImage) async -> String? {
        await Task.detached(priority: .utility) { () -> String? in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ko-KR", "en-US"]
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            let skip: Set<String> = ["공유", "share", "medium", "…", "..."]
            let parts = (request.results ?? [])
                .sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces) }
                .filter { $0.count >= 2 && !skip.contains($0.lowercased()) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }.value
    }
}

/// One line per screen read or title judgment, in
/// ~/Library/Application Support/ResearchTimer/reads.log (JSON lines)
struct ReadLogEntry: Codable {
    let time: Date
    let kind: String        // "screen" (window header read) or "title" (on-device model judgment)
    let app: String
    let reason: String
    let chars: Int          // characters read off the screen, or the title's length
    let ms: Int             // how long it took
    let research: Bool?     // the verdict; nil if there was none
}
