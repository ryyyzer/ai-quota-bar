import AIQuotaCore
import AppKit
import SwiftUI

@main
enum AIQuotaBar {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--probe-once") {
            Task.detached { exit(await probe()) }
            dispatchMain()
        }

        let app = NSApplication.shared
        let delegate = StatusController()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private static func probe() async -> Int32 {
        var snapshot = QuotaCache.load()
        async let codex = QuotaCollector.collect(.chatGPT)
        async let agy = QuotaCollector.collect(.antigravity)
        snapshot.apply(await codex, to: .chatGPT)
        snapshot.apply(await agy, to: .antigravity)
        do {
            let output = try QuotaCache.save(snapshot)
            FileHandle.standardOutput.write(output)
            FileHandle.standardOutput.write(Data([0x0A]))
        } catch {
            FileHandle.standardError.write(Data("AIQuotaBar: 无法写入额度缓存\n".utf8))
            return 1
        }
        return snapshot.chatGPT.error == nil && snapshot.antigravity.error == nil ? 0 : 1
    }
}

@MainActor
private final class StatusController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = QuotaModel()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let mouseDownEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var escapeMonitor: Any?
    private var isPopoverHighlighted = false
    private var isTrackingMenu = false
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = statusItem.button else { return }
        button.action = nil
        button.imagePosition = .imageOnly
        model.statusChanged = { [weak self] in self?.updateStatus() }
        updateStatus()

        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: QuotaPanel(model: model))
        // Consume presses before NSButton can start its own highlight tracking loop.
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseDownEvents) { [weak self] event in
            guard let self else { return event }
            return handleLocalClick(event)
        }
        if model.launchesAtLogin { model.setLaunchAtLogin(true) }
        model.refresh()
        timer = Timer(timeInterval: 600, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        if let timer {
            timer.tolerance = 10
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func updateStatus() {
        let readings = model.snapshot.visibleProviders.map { provider in
            let weekly = model.snapshot[provider].quota?.weekly
            return (provider: provider, percent: weekly.map { "\($0.remainingPercent)%" } ?? "--")
        }
        statusItem.button?.image = StatusReadout.image(for: readings)
        let status = readings.map {
            "\($0.provider.title) 周剩余 \($0.percent)"
        }.joined(separator: "，")
        statusItem.button?.setAccessibilityLabel(status)
        updateStatusHighlight()
    }

    private func updateStatusHighlight() {
        statusItem.button?.highlight(isPopoverHighlighted || isTrackingMenu)
    }

    func popoverWillClose(_ notification: Notification) {
        isPopoverHighlighted = false
        updateStatusHighlight()
    }

    func popoverDidClose(_ notification: Notification) {
        isPopoverHighlighted = false
        stopMonitoringPopoverEvents()
        updateStatusHighlight()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopMonitoringPopoverEvents()
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        localClickMonitor = nil
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let refreshTask = model.refreshTask else { return .terminateNow }
        timer?.invalidate()
        Task {
            await refreshTask.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func handleLocalClick(_ event: NSEvent) -> NSEvent? {
        guard !isTrackingMenu else { return event }
        guard let button = statusItem.button,
              let buttonWindow = button.window,
              event.window === buttonWindow,
              button.bounds.contains(button.convert(event.locationInWindow, from: nil)) else {
            if popover.isShown, event.window !== popover.contentViewController?.view.window {
                closePopover()
            }
            return event
        }

        if event.type == .rightMouseDown {
            showContextMenu(from: button)
        } else if popover.isShown {
            closePopover()
        } else {
            isPopoverHighlighted = true
            button.highlight(true)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if popover.isShown {
                popover.contentViewController?.view.window?.makeKey()
                startMonitoringPopoverEvents()
            } else {
                isPopoverHighlighted = false
                updateStatusHighlight()
            }
        }
        return nil
    }

    private func closePopover() {
        guard popover.isShown else { return }
        isPopoverHighlighted = false
        updateStatusHighlight()
        popover.performClose(nil)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        isTrackingMenu = true
        button.highlight(true)
        closePopover()
        defer {
            isTrackingMenu = false
            updateStatusHighlight()
        }

        let menu = NSMenu()
        let refreshItem = menu.addItem(withTitle: "立即刷新", action: #selector(refresh), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(.separator())
        let quitItem = menu.addItem(withTitle: "退出 AIQuotaBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quitItem.target = NSApp
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 2), in: button)
    }

    private func startMonitoringPopoverEvents() {
        stopMonitoringPopoverEvents()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDownEvents) { [weak self] _ in
            self?.closePopover()
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, popover.isShown, event.keyCode == 53 else { return event } // Escape
            closePopover()
            return nil
        }
    }

    private func stopMonitoringPopoverEvents() {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        globalClickMonitor = nil
        escapeMonitor = nil
    }

    @objc private func refresh() { model.refresh() }
}

@MainActor
private enum StatusReadout {
    static func image(for readings: [(provider: Provider, percent: String)]) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.black
        ]
        let labels = readings.map { NSAttributedString(string: $0.percent, attributes: attributes) }
        let icons = readings.map { $0.provider.icon(template: true) }
        let iconSize: CGFloat = 15
        let labelGap: CGFloat = 3
        let providerGap: CGFloat = 7
        let labelWidth = ceil(NSAttributedString(string: "100%", attributes: attributes).size().width)
        let readingWidth = iconSize + labelGap + labelWidth
        let size = NSSize(width: CGFloat(readings.count) * (readingWidth + providerGap) - providerGap,
                          height: 18)

        // The drawing handler renders at the destination backing scale, including Retina.
        let image = NSImage(size: size, flipped: false) { rect in
            var x = rect.minX
            for (icon, label) in zip(icons, labels) {
                icon.draw(in: NSRect(x: x, y: rect.midY - iconSize / 2, width: iconSize, height: iconSize))
                label.draw(at: NSPoint(x: x + iconSize + labelGap, y: rect.midY - label.size().height / 2))
                x += readingWidth + providerGap
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
