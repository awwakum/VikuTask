import AppKit
import SwiftUI

/// AppKit status bar item + popover hosting `MenuBarPopoverView`, allowing programmatic open via global hotkey.
@MainActor
public final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let store: AppStore

    public init(store: AppStore) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        configureStatusButton()
        configurePopover()
        updateBadge()
    }

    public func updateBadge() {
        guard let button = statusItem.button else { return }
        let count = store.menuBarBadgeCount
        if store.isConfigured && store.showMenuBarCount && count > 0 {
            button.title = " \(count)"
        } else {
            button.title = ""
        }
        button.toolTip = L10n.string("menubar.tooltip")
    }

    public func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            openPopover(focusQuickAdd: false)
        }
    }

    public func openPopover(focusQuickAdd: Bool) {
        guard let button = statusItem.button else { return }
        store.shouldFocusQuickAddInPopover = focusQuickAdd
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover.contentViewController?.view.window?.makeKey()
        Task {
            await store.refreshOnActivation()
        }
    }

    public func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "VikuTask")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(statusButtonClicked)
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 380, height: 480)
        popover.delegate = self

        let contentView = MenuBarPopoverView(
            store: store,
            onOpenMainWindow: { [weak self] in
                self?.closePopover()
                self?.store.onOpenMainWindow?()
            },
            onOpenSettings: { [weak self] in
                self?.closePopover()
                NSApp.activate(ignoringOtherApps: true)
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: contentView)
    }

    @objc private func statusButtonClicked() {
        togglePopover()
    }
}
