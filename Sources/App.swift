import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store!
    var tracker: Tracker!
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Quit if another copy is already running, so time is not counted twice
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }

        store = Store()
        tracker = Tracker(store: store)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "연구시간")
            b.imagePosition = .imageLeading
            b.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            b.target = self
            b.action = #selector(togglePopover(_:))
            b.toolTip = "ResearchTimer"
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        let host = NSHostingController(
            rootView: PopoverView().environmentObject(store).environmentObject(tracker))
        // Don't let SwiftUI's full content height size the popover: it would grow past the
        // top of the screen. The popover gets a fixed size and the content scrolls inside it.
        host.sizingOptions = []
        popover.contentViewController = host
        popover.contentSize = NSSize(width: 340, height: 620)

        tracker.onTick = { [weak self] in self?.updateStatus() }
        tracker.start()
    }

    func applicationWillTerminate(_ n: Notification) {
        tracker?.finish()
    }

    /// Menu bar: "today | this week", e.g. "3:42 | 52h". Dimmed when not researching
    func updateStatus() {
        guard let b = statusItem?.button else { return }
        let week = store.weekStatus()
        b.title = " " + Fmt.clock(store.researchTotal(store.today)) + " | \(Int(week.total / 3600))h"
        if case .researching = tracker.state {
            b.appearsDisabled = false
        } else {
            b.appearsDisabled = true
        }
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let b = statusItem.button {
            // Fit below the menu bar on small screens
            let available = (b.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
            popover.contentSize = NSSize(width: 340, height: min(620, available - 40))
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func openSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "ResearchTimer 설정"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView().environmentObject(store))
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func exportCSV() {
        popover.performClose(nil)
        store.save()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "연구시간-\(Store.key(Date())).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            try? store.csv().write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

@main
struct ResearchTimerMain {
    @MainActor static func main() {
        let application = NSApplication.shared
        let appDelegate = AppDelegate()
        application.delegate = appDelegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(appDelegate) { application.run() }
    }
}
