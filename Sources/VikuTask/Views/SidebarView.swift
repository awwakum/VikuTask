import SwiftUI
import VikunjaCore

/// Navigation sidebar containing Smart Filters, Favorite Projects, Nested Project Tree, and Saved Filters.
struct SidebarView: View {
    @Bindable var store: AppStore
    @State private var projectToDelete: VikunjaProject?

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $store.selection) {
                Section(L10n.string("sidebar.smart")) {
                    ForEach(SmartFilter.allCases, id: \.self) { smart in
                        smartRow(for: smart)
                            .tag(SidebarSelection.smart(smart))
                    }
                }

                if !store.favoriteProjects.isEmpty {
                    Section(L10n.string("sidebar.favorites")) {
                        ForEach(store.favoriteProjects) { project in
                            projectLabel(project)
                                .tag(SidebarSelection.project(project.id))
                        }
                    }
                }

                Section {
                    ForEach(store.projectTree) { node in
                        ProjectTreeRow(
                            node: node,
                            counts: store.counts.byProject,
                            fontSize: store.projectListFontSize,
                            onCreateSubproject: { parentId in
                                store.projectSheetMode = .create(parentId: parentId)
                            },
                            onEdit: { project in
                                store.projectSheetMode = .edit(project)
                            },
                            onArchive: { project in
                                Task { await store.archiveProject(id: project.id) }
                            },
                            onDelete: { project in
                                projectToDelete = project
                            }
                        )
                    }
                } header: {
                    HStack {
                        Text(L10n.string("sidebar.projects"))
                        Spacer()
                        Button {
                            store.projectSheetMode = .create(parentId: nil)
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !store.savedFilters.isEmpty {
                    Section(L10n.string("sidebar.filters")) {
                        ForEach(store.savedFilters) { filter in
                            Label {
                                Text(filter.title)
                                    .font(.system(size: store.projectListFontSize))
                            } icon: {
                                Image(systemName: "line.3.horizontal.decrease.circle")
                                    .font(.system(size: store.projectListFontSize))
                            }
                            .tag(SidebarSelection.savedFilter(filter.id))
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            HStack(spacing: 8) {
                if store.isSyncing {
                    ProgressView()
                        .controlSize(.mini)
                    Text(L10n.string("sidebar.syncing"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let syncedAt = store.lastSyncedAt {
                    Image(systemName: "checkmark.icloud")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(L10n.formatted(
                        "sidebar.last_synced",
                        syncedAt.formatted(date: .omitted, time: .shortened)
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text(L10n.string("sidebar.never_synced"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    store.projectSheetMode = .create(parentId: nil)
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
                .help(L10n.string("sidebar.new_project"))

                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
                .disabled(store.isSyncing)
                .help(L10n.string("command.refresh"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .alert(
            L10n.string("project.delete_confirm_title"),
            isPresented: Binding(
                get: { projectToDelete != nil },
                set: { if !$0 { projectToDelete = nil } }
            ),
            presenting: projectToDelete
        ) { project in
            Button(L10n.string("common.delete"), role: .destructive) {
                Task { await store.deleteProject(id: project.id) }
            }
            Button(L10n.string("common.cancel"), role: .cancel) {}
        } message: { _ in
            Text(L10n.string("project.delete_confirm_message"))
        }
    }

    @ViewBuilder
    private func smartRow(for smart: SmartFilter) -> some View {
        let count = badgeCount(for: smart)
        let fontSize = store.smartListFontSize
        let badgeSize = max(10, fontSize - 2)
        HStack {
            Label {
                Text(VikunjaStyle.smartFilterTitle(smart))
                    .font(.system(size: fontSize))
            } icon: {
                Image(systemName: VikunjaStyle.smartFilterIcon(smart))
                    .font(.system(size: fontSize))
                    .foregroundStyle(VikunjaStyle.smartFilterTint(smart))
            }
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: badgeSize).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        smart == .overdue ? Color.red.opacity(0.18) : Color.secondary.opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(smart == .overdue ? .red : .secondary)
            }
        }
    }

    private func badgeCount(for smart: SmartFilter) -> Int {
        switch smart {
        case .today: return store.counts.today
        case .overdue: return store.counts.overdue
        case .upcoming: return store.counts.upcoming
        case .all: return store.counts.allOpen
        case .favorites: return store.counts.favorites
        }
    }

    private func projectLabel(_ project: VikunjaProject) -> some View {
        ProjectSidebarRowContent(
            title: project.title,
            hexColor: project.hexColor,
            openCount: store.counts.byProject[project.id],
            fontSize: store.projectListFontSize
        )
    }
}

private struct ProjectSidebarRowContent: View {
    let title: String
    let hexColor: String
    let openCount: Int?
    let fontSize: Double

    var body: some View {
        let dotSize = max(7, round(fontSize * 0.68))
        let countSize = max(10, fontSize - 2)
        HStack(spacing: 8) {
            Circle()
                .fill(Color(vikunjaHex: hexColor, fallback: .accentColor))
                .frame(width: dotSize, height: dotSize)
            Text(title)
                .font(.system(size: fontSize))
                .lineLimit(1)
            Spacer()
            if let openCount, openCount > 0 {
                Text("\(openCount)")
                    .font(.system(size: countSize).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ProjectTreeRow: View {
    let node: ProjectNode
    let counts: [Int: Int]
    let fontSize: Double
    let onCreateSubproject: (Int) -> Void
    let onEdit: (VikunjaProject) -> Void
    let onArchive: (VikunjaProject) -> Void
    let onDelete: (VikunjaProject) -> Void

    @State private var isExpanded = true

    var body: some View {
        if node.children.isEmpty {
            rowContent
                .tag(SidebarSelection.project(node.project.id))
        } else {
            DisclosureGroup(isExpanded: $isExpanded) {
                ForEach(node.children) { child in
                    ProjectTreeRow(
                        node: child,
                        counts: counts,
                        fontSize: fontSize,
                        onCreateSubproject: onCreateSubproject,
                        onEdit: onEdit,
                        onArchive: onArchive,
                        onDelete: onDelete
                    )
                }
            } label: {
                rowContent
            }
            .tag(SidebarSelection.project(node.project.id))
        }
    }

    private var rowContent: some View {
        ProjectSidebarRowContent(
            title: node.project.title,
            hexColor: node.project.hexColor,
            openCount: counts[node.project.id],
            fontSize: fontSize
        )
        .contextMenu {
            Button(L10n.string("project.add_subproject")) {
                onCreateSubproject(node.project.id)
            }
            Button(L10n.string("project.edit")) {
                onEdit(node.project)
            }
            Divider()
            Button(L10n.string("project.archive")) {
                onArchive(node.project)
            }
            Button(L10n.string("project.delete"), role: .destructive) {
                onDelete(node.project)
            }
        }
    }
}
