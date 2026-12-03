#if os(macOS)
import SwiftUI
import AppKit
import Observation

@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = ApalagiModule.makePresenter()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private let taskMenu = NSMenu()
    private let input = MenuTaskInput(frame: .zero)
    private var menuIsOpen = false
    private let syncStatusItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private lazy var syncNowItem = NSMenuItem(title: "Sync Now", action: #selector(syncNow), keyEquivalent: "r")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        taskMenu.delegate = self
        taskMenu.autoenablesItems = false
        syncNowItem.target = self
        syncStatusItem.isEnabled = false
        statusItem?.menu = taskMenu
        input.font = .menuFont(ofSize: 0)
        input.textColor = .labelColor
        input.insertionPointColor = .labelColor
        input.isRichText = false
        input.drawsBackground = false
        input.backgroundColor = .clear
        input.focusRingType = .none
        input.textContainerInset = NSSize(width: 0, height: 2)
        input.textContainer?.lineFragmentPadding = 0
        input.textContainer?.maximumNumberOfLines = 1
        input.textContainer?.lineBreakMode = .byTruncatingTail
        input.onSubmit = { [weak self] in self?.addTask() }
        input.setAccessibilityLabel("Add a task")
        observeItems()
        store.scheduleSync()
    }

    private func observeItems() {
        withObservationTracking {
            _ = store.items
            updateSyncStatus()
            let total = store.totalTaskCount
            let done = store.completedTaskCount
            statusItem?.button?.title = done == total ? "" : "\(done)/\(total)"
            statusItem?.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Tasks")
            statusItem?.button?.imagePosition = .imageLeading
            statusItem?.button?.setAccessibilityLabel("\(done) of \(total) tasks completed")
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeItems()
                if self.menuIsOpen {
                    self.menuNeedsUpdate(self.taskMenu)
                    self.taskMenu.update()
                }
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        store.scheduleSync()
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        store.scheduleSync()
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
    }

    private func updateSyncStatus() {
        let status = store.syncing ? "Syncing…" : !store.syncEnabled ? "Sync is off" :
            store.status.isEmpty ? "Ready to sync" : store.status
        syncStatusItem.title = String(status.prefix(80))
        syncStatusItem.toolTip = status
        syncNowItem.title = store.syncing ? "Syncing…" : "Sync Now"
        syncNowItem.isEnabled = store.syncEnabled && !store.syncing
        statusItem?.button?.toolTip = "Apalagi: " + status
    }

    @objc private func syncNow() {
        Task { await store.sync() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let remaining = store.remainingTasks
        if remaining.isEmpty {
            let empty = NSMenuItem(title: "All done", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for task in remaining {
            menu.addItem(taskItem(task))
        }
        let completed = store.completedTasks
        if !completed.isEmpty {
            menu.addItem(.separator())
            let heading = NSMenuItem(title: "Done", action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for task in completed {
                menu.addItem(taskItem(task))
            }
        }
        menu.addItem(.separator())
        let fieldItem = NSMenuItem()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        input.frame = NSRect(x: 20, y: 2, width: 240, height: 20)
        container.addSubview(input)
        fieldItem.view = container
        menu.addItem(fieldItem)
        menu.addItem(.separator())
        updateSyncStatus()
        menu.addItem(syncStatusItem)
        menu.addItem(syncNowItem)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = nil
        if #available(macOS 27.0, *) {
            settings.preferredImageVisibility = .hidden
        }
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit Apalagi", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func taskItem(_ task: ApalagiItem) -> NSMenuItem {
        // Custom-view controls receive clicks without NSMenu's automatic dismissal.
        let item = NSMenuItem(title: task.title, action: nil, keyEquivalent: "")
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        let button = NSButton(title: task.title, target: self, action: #selector(completeTask(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(task.id.uuidString)
        button.frame = NSRect(x: 18, y: 2, width: 244, height: 22)
        button.isBordered = false
        button.alignment = .left
        button.imagePosition = .imageLeading
        button.image = NSImage(systemSymbolName: task.isCompleted ? "checkmark.circle.fill" : "circle",
                               accessibilityDescription: nil)
        button.font = .menuFont(ofSize: 0)
        button.lineBreakMode = .byTruncatingTail
        button.attributedTitle = taskTitle(task.title, completed: task.isCompleted)
        button.setAccessibilityLabel("\(task.title), \(task.isCompleted ? "mark incomplete" : "mark complete")")
        row.addSubview(button)
        item.view = row
        return item
    }

    private func taskTitle(_ title: String, completed: Bool) -> NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .strikethroughStyle: completed ? NSUnderlineStyle.single.rawValue : 0,
            .foregroundColor: completed ? NSColor.secondaryLabelColor : NSColor.labelColor,
            .font: NSFont.menuFont(ofSize: 0)
        ])
    }

    @objc private func completeTask(_ sender: NSButton) {
        guard let value = sender.identifier?.rawValue, let id = UUID(uuidString: value),
              let task = store.items.first(where: { $0.id == id }) else { return }
        sender.isEnabled = false
        sender.attributedTitle = taskTitle(task.title, completed: !task.isCompleted)
        sender.image = NSImage(systemSymbolName: task.isCompleted ? "circle" : "checkmark.circle.fill",
                               accessibilityDescription: nil)
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            sender.animator().alphaValue = 0.35
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.store.toggle(task)
                self.menuNeedsUpdate(self.taskMenu)
                self.taskMenu.update()
            }
        }
    }

    @objc private func addTask() {
        let title = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        guard title.unicodeScalars.count <= 160 else {
            input.toolTip = "Todo titles can contain at most 160 characters."
            NSSound.beep()
            return
        }
        input.toolTip = nil
        store.save(ApalagiItem(title: title))
        input.string = ""
        input.needsDisplay = true
        let window = input.window
        menuNeedsUpdate(taskMenu)
        taskMenu.update()
        window?.makeFirstResponder(input)
        if let row = taskMenu.items.first?.view {
            row.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
                row.animator().alphaValue = 1
            }
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 520),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Apalagi Settings"
            window.contentView = NSHostingView(rootView: store.router.settingsView(presenter: store).formStyle(.grouped))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApplication.shared.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

/// A transparent editor avoids NSTextField's cell and shared field-editor chrome.
private final class MenuTaskInput: NSTextView {
    var onSubmit: (() -> Void)?

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            ("Add a task…" as NSString).draw(
                at: NSPoint(x: 0, y: textContainerInset.height),
                withAttributes: [
                    .font: font ?? NSFont.menuFont(ofSize: 0),
                    .foregroundColor: NSColor.placeholderTextColor
                ]
            )
        }
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76) && !hasMarkedText() {
            onSubmit?()
        } else if event.keyCode == 53 {
            enclosingMenuItem?.menu?.cancelTracking()
        } else {
            super.keyDown(with: event)
        }
    }
}
#endif
