#if os(macOS)
import SwiftUI
import AppKit
import Observation

@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSTextFieldDelegate {
    private let store = ApalagiModule.makePresenter()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private let taskMenu = NSMenu()
    private let input = NSTextField()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        taskMenu.delegate = self
        statusItem?.menu = taskMenu
        // Draw only the text interior, so the native cell cannot add a bezel or fill.
        let cell = MenuInputCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isScrollable = true
        cell.wraps = false
        cell.isBordered = false
        cell.isBezeled = false
        cell.drawsBackground = false
        input.cell = cell
        input.placeholderString = "Add a task…"
        input.font = .menuFont(ofSize: 0)
        input.isBordered = false
        input.isBezeled = false
        input.backgroundColor = .clear
        input.cell?.isBezeled = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.delegate = self
        input.target = self
        input.action = #selector(addTask)
        input.setAccessibilityLabel("Add a task")
        observeItems()
        store.scheduleSync()
    }

    private func observeItems() {
        withObservationTracking {
            let total = store.totalTaskCount
            let done = store.completedTaskCount
            statusItem?.button?.title = total == 0 ? "" : "\(done)/\(total)"
            statusItem?.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Tasks")
            statusItem?.button?.imagePosition = .imageLeading
            statusItem?.button?.setAccessibilityLabel("\(done) of \(total) tasks completed")
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeItems() }
        }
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
            let item = NSMenuItem(title: task.title, action: #selector(completeTask(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = task.id
            item.image = NSImage(systemSymbolName: "circle", accessibilityDescription: "Mark complete")
            menu.addItem(item)
        }
        let completed = store.completedTasks
        if !completed.isEmpty {
            menu.addItem(.separator())
            let heading = NSMenuItem(title: "Done", action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for task in completed {
                let item = NSMenuItem(title: task.title, action: #selector(completeTask(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = task.id
                item.attributedTitle = NSAttributedString(string: task.title, attributes: [
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .font: NSFont.menuFont(ofSize: 0)
                ])
                item.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Mark incomplete")
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let fieldItem = NSMenuItem()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 36))
        input.frame = NSRect(x: 20, y: 8, width: 240, height: 20)
        container.addSubview(input)
        fieldItem.view = container
        menu.addItem(fieldItem)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = nil
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit Apalagi", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        store.scheduleSync()
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        // The shared field editor has its own background while the input is focused.
        if let editor = input.currentEditor() as? NSTextView {
            editor.drawsBackground = false
            editor.backgroundColor = .clear
        }
    }

    @objc private func completeTask(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let task = store.items.first(where: { $0.id == id }) else { return }
        store.toggle(task)
    }

    @objc private func addTask() {
        let title = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        store.save(ApalagiItem(title: title))
        input.stringValue = ""
        taskMenu.cancelTracking()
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

/// Avoids the text field cell's standard background and bezel drawing.
private final class MenuInputCell: NSTextFieldCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        drawInterior(withFrame: cellFrame, in: controlView)
    }
}
#endif
