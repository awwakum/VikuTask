import SwiftUI

@main
struct VikunjaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("VikuTask", id: "main") {
            RootWindowView(store: appDelegate.store, appDelegate: appDelegate)
                .frame(minWidth: 920, minHeight: 580)
        }
        .defaultSize(width: 1120, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.string("command.new_task")) {
                    NotificationCenter.default.post(name: .vikunjaFocusNewTask, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(L10n.string("command.new_project")) {
                    appDelegate.store.projectSheetMode = .create(parentId: nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandGroup(after: .toolbar) {
                Button(L10n.string("command.refresh")) {
                    Task { await appDelegate.store.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(L10n.string("command.search")) {
                    NotificationCenter.default.post(name: .vikunjaFocusSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
            }
        }

        Settings {
            SettingsView(store: appDelegate.store)
        }
    }
}

extension Notification.Name {
    static let vikunjaFocusNewTask = Notification.Name("vikunja.focusNewTask")
    static let vikunjaFocusSearch = Notification.Name("vikunja.focusSearch")
}
