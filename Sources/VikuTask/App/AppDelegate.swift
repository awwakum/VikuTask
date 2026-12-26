import AppKit
import SwiftUI
@preconcurrency import UserNotifications
import VikunjaCore

/// Coordinates window closing/reopening, Dock activation policy, notification clicks, and Menu Bar setup.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    public let store = AppStore()
    private let hotKeyManager = GlobalHotKeyManager()
    private var statusBarController: StatusBarController?
    private weak var mainWindow: NSWindow?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
        }

        let statusBar = StatusBarController(store: store)
        self.statusBarController = statusBar

        store.onMenuBarNeedsUpdate = { [weak statusBar] in
            statusBar?.updateBadge()
        }
        store.onOpenMainWindow = { [weak self] in
            self?.showMainWindow()
        }
        store.onHotKeyChanged = { [weak self] shortcut in
            self?.registerHotKey(shortcut)
        }

        registerHotKey(store.hotKeyShortcut)

        Task {
            await store.bootstrap()
        }

        DispatchQueue.main.async { [weak self] in
            self?.attachMainWindowDelegate()
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationDidBecomeActive(_ notification: Notification) {
        Task {
            await store.refreshOnActivation()
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    public func attachMainWindowDelegate(_ window: NSWindow? = nil) {
        let candidate = window ?? NSApp.windows.first(where: { $0.identifier?.rawValue == "main" || $0.title == "VikuTask" })
        if let candidate {
            mainWindow = candidate
            candidate.delegate = self
            candidate.titleVisibility = .hidden
            candidate.titlebarAppearsTransparent = true
            candidate.titlebarSeparatorStyle = .none
        }
    }

    public func showMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
        } else if let fallback = NSApp.windows.first(where: { $0.canBecomeMain }) {
            mainWindow = fallback
            fallback.delegate = self
            fallback.makeKeyAndOrderFront(nil)
        }
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === mainWindow {
            sender.orderOut(nil)
            if !store.showDockIconWhenClosed {
                NSApp.setActivationPolicy(.accessory)
            }
            return false
        }
        return true
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let taskId = response.notification.request.content.userInfo["taskId"] as? Int
        Task { @MainActor [weak self] in
            if let taskId {
                self?.store.openTaskById(taskId)
            } else {
                self?.showMainWindow()
            }
        }
        completionHandler()
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    private func registerHotKey(_ shortcut: HotKeyShortcut) {
        hotKeyManager.register(shortcut: shortcut) { [weak self] in
            self?.statusBarController?.openPopover(focusQuickAdd: true)
        }
    }
}
