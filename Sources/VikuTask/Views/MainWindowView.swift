import SwiftUI
import VikunjaCore

/// Three-column macOS workspace: Sidebar, Task List, and Task Inspector.
struct MainWindowView: View {
    @Bindable var store: AppStore

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 210, ideal: 245, max: 320)
        } content: {
            TaskListView(store: store)
                .navigationSplitViewColumnWidth(min: 320, ideal: 420, max: 560)
        } detail: {
            if let task = store.selectedTask {
                TaskInspectorView(store: store, task: task)
                    .id(task.id)
            } else {
                ContentUnavailableView(
                    L10n.string("app.name"),
                    systemImage: "checklist",
                    description: Text(L10n.string("tasks.select_prompt"))
                )
            }
        }
        .id(store.language)
        .toolbarBackground(.hidden, for: .windowToolbar)
    }
}
