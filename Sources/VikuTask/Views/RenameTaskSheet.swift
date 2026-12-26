import SwiftUI
import VikunjaCore

/// Modal sheet for renaming a task title.
struct RenameTaskSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: AppStore
    let task: VikunjaTask

    @State private var title: String
    @State private var isSaving = false
    @FocusState private var isTitleFocused: Bool

    init(store: AppStore, task: VikunjaTask) {
        self.store = store
        self.task = task
        _title = State(initialValue: task.title)
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty && trimmedTitle != task.title && !isSaving
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.string("tasks.rename_title"))
                .font(.title2.bold())

            TextField(L10n.string("tasks.title_placeholder"), text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)
                .onSubmit {
                    save()
                }

            HStack {
                Spacer()
                Button(L10n.string("common.cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.string("common.save")) {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            DispatchQueue.main.async {
                isTitleFocused = true
            }
        }
    }

    private func save() {
        guard canSave else { return }
        let updatedTitle = trimmedTitle
        isSaving = true
        Task {
            await store.updateTaskDetails(taskId: task.id, title: .value(updatedTitle))
            isSaving = false
            dismiss()
        }
    }
}
