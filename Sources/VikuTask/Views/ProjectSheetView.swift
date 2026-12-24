import SwiftUI
import VikunjaCore

/// Modal sheet for creating or editing a Vikunja project.
struct ProjectSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: AppStore
    let mode: AppStore.ProjectSheetMode

    @State private var title: String
    @State private var description: String
    @State private var parentProjectId: Int?
    @State private var hexColor: String
    @State private var isFavorite: Bool
    @State private var isSaving = false

    init(store: AppStore, mode: AppStore.ProjectSheetMode) {
        self.store = store
        self.mode = mode
        switch mode {
        case .create(let parentId):
            _title = State(initialValue: "")
            _description = State(initialValue: "")
            _parentProjectId = State(initialValue: parentId)
            _hexColor = State(initialValue: VikunjaStyle.presetHexColors[0])
            _isFavorite = State(initialValue: false)
        case .edit(let project):
            _title = State(initialValue: project.title)
            _description = State(initialValue: project.description)
            _parentProjectId = State(initialValue: project.effectiveParentId)
            _hexColor = State(initialValue: project.hexColor.isEmpty ? VikunjaStyle.presetHexColors[0] : project.hexColor)
            _isFavorite = State(initialValue: project.isFavorite)
        }
    }

    private var availableParentProjects: [FlattenedProjectOption] {
        guard case .edit(let editing) = mode else {
            return store.flattenedProjects
        }
        return store.flattenedProjects.filter { $0.project.id != editing.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isCreate ? L10n.string("project.sheet_create") : L10n.string("project.sheet_edit"))
                .font(.title2.bold())

            Form {
                TextField(L10n.string("project.title_placeholder"), text: $title)

                HStack {
                    Text(L10n.string("project.parent"))
                    Spacer()
                    ProjectHierarchyPicker(
                        projects: availableParentProjects,
                        selection: $parentProjectId,
                        includeNoneOption: true,
                        noneTitle: L10n.string("project.no_parent")
                    )
                    .frame(maxWidth: 240)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.string("project.color"))
                    HStack(spacing: 8) {
                        ForEach(VikunjaStyle.presetHexColors, id: \.self) { colorHex in
                            Circle()
                                .fill(Color(vikunjaHex: colorHex))
                                .frame(width: 22, height: 22)
                                .overlay {
                                    if hexColor.caseInsensitiveCompare(colorHex) == .orderedSame {
                                        Image(systemName: "checkmark")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture {
                                    hexColor = colorHex
                                }
                        }
                    }
                }

                Toggle(L10n.string("project.favorite"), isOn: $isFavorite)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("project.description"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $description)
                        .font(.body)
                        .frame(height: 80)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.25))
                        )
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(L10n.string("common.cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(isCreate ? L10n.string("common.create") : L10n.string("common.save")) {
                    Task {
                        isSaving = true
                        switch mode {
                        case .create:
                            await store.createProject(
                                title: title,
                                description: description,
                                parentProjectId: parentProjectId,
                                hexColor: hexColor,
                                isFavorite: isFavorite
                            )
                        case .edit(let project):
                            await store.updateProject(
                                id: project.id,
                                title: title,
                                description: description,
                                parentProjectId: parentProjectId,
                                hexColor: hexColor,
                                isFavorite: isFavorite
                            )
                        }
                        isSaving = false
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var isCreate: Bool {
        if case .create = mode { return true }
        return false
    }
}
