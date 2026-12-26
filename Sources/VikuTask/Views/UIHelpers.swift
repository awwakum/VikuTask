import AppKit
import SwiftUI
import VikunjaCore

// MARK: - Color Helpers

extension Color {
    init(vikunjaHex: String, fallback: Color = .accentColor) {
        let cleaned = vikunjaHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let intVal = UInt64(cleaned, radix: 16) else {
            self = fallback
            return
        }
        let r = Double((intVal >> 16) & 0xFF) / 255.0
        let g = Double((intVal >> 8) & 0xFF) / 255.0
        let b = Double(intVal & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

enum VikunjaStyle {
    static let presetHexColors = [
        "2563EB", "0891B2", "059669", "D97706", "DC2626", "7C3AED", "DB2777", "4B5563"
    ]

    static func priorityColor(_ priority: Int) -> Color {
        switch priority {
        case 5: return .purple
        case 4: return .red
        case 3: return .orange
        case 2: return .blue
        case 1: return .teal
        default: return .secondary.opacity(0.6)
        }
    }

    @MainActor
    static func priorityLabel(_ priority: Int) -> String {
        switch priority {
        case 1: return L10n.string("priority.low")
        case 2: return L10n.string("priority.medium")
        case 3: return L10n.string("priority.high")
        case 4: return L10n.string("priority.urgent")
        case 5: return L10n.string("priority.critical")
        default: return L10n.string("priority.none")
        }
    }

    @MainActor
    static func dueDateLabel(_ date: Date, isOverdue: Bool) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            if TaskQueryEngine.hasExplicitTime(date) {
                return "\(L10n.string("due.today")), \(date.formatted(date: .omitted, time: .shortened))"
            }
            return L10n.string("due.today")
        }
        if calendar.isDateInTomorrow(date) {
            return L10n.string("due.tomorrow")
        }
        var formatted = date.formatted(date: .abbreviated, time: TaskQueryEngine.hasExplicitTime(date) ? .shortened : .omitted)
        if isOverdue {
            formatted = formatted.trimmingCharacters(in: .whitespaces)
        }
        return formatted
    }

    @MainActor
    static func smartFilterTitle(_ smart: SmartFilter) -> String {
        switch smart {
        case .today: return L10n.string("smart.today")
        case .overdue: return L10n.string("smart.overdue")
        case .upcoming: return L10n.string("smart.upcoming")
        case .all: return L10n.string("smart.all")
        case .favorites: return L10n.string("smart.favorites")
        }
    }

    static func smartFilterIcon(_ smart: SmartFilter) -> String {
        switch smart {
        case .today: return "sun.max.fill"
        case .overdue: return "exclamationmark.circle.fill"
        case .upcoming: return "calendar"
        case .all: return "tray.full.fill"
        case .favorites: return "star.fill"
        }
    }

    static func smartFilterTint(_ smart: SmartFilter) -> Color {
        switch smart {
        case .today: return .orange
        case .overdue: return .red
        case .upcoming: return .blue
        case .all: return .secondary
        case .favorites: return .yellow
        }
    }

    @MainActor
    static func sectionTitle(for store: AppStore) -> String {
        switch store.selection {
        case .smart(let smart):
            return smartFilterTitle(smart)
        case .project(let id):
            return store.projectsById[id]?.title ?? L10n.string("app.name")
        case .savedFilter(let id):
            return store.savedFilters.first(where: { $0.id == id })?.title ?? L10n.string("sidebar.filters")
        }
    }

    @MainActor
    static func relationTitle(_ kind: RelationKind) -> String {
        switch kind {
        case .subtask: return L10n.string("relation.subtask")
        case .parenttask: return L10n.string("relation.parenttask")
        case .blocking: return L10n.string("relation.blocking")
        case .blocked: return L10n.string("relation.blocked")
        case .related: return L10n.string("relation.related")
        case .duplicates: return L10n.string("relation.duplicates")
        case .duplicateof: return L10n.string("relation.duplicateof")
        case .precedes, .follows, .copiedfrom, .copiedto, .unknown:
            return kind.rawValue.capitalized
        }
    }
}

// MARK: - Reusable Components

/// Shared completion checkbox button styled by task priority.
struct TaskCheckboxButton: View {
    let isDone: Bool
    let priority: Int
    var size: CGFloat = 17
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(
                        isDone ? Color.accentColor : VikunjaStyle.priorityColor(priority),
                        lineWidth: 1.75
                    )
                    .background(
                        Circle().fill(isDone ? Color.accentColor : Color.clear)
                    )
                    .frame(width: size, height: size)

                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: max(8, round(size * 0.58)), weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Dismissible error banner shown when an API call fails.
struct ErrorBannerView: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button(L10n.string("common.dismiss"), action: onDismiss)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.12))
    }
}

/// Indented picker listing active projects for task creation or moving.
struct ProjectHierarchyPicker: View {
    let projects: [FlattenedProjectOption]
    @Binding var selection: Int?
    let includeNoneOption: Bool
    let noneTitle: String

    init(
        projects: [FlattenedProjectOption],
        selection: Binding<Int?>,
        includeNoneOption: Bool = false,
        noneTitle: String = ""
    ) {
        self.projects = projects
        self._selection = selection
        self.includeNoneOption = includeNoneOption
        self.noneTitle = noneTitle
    }

    var body: some View {
        Picker("", selection: $selection) {
            if includeNoneOption {
                Text(noneTitle).tag(Int?.none)
            }
            ForEach(projects) { option in
                let prefix = String(repeating: "  ", count: option.depth)
                Text("\(prefix)\(option.project.title)")
                    .tag(Optional(option.project.id))
            }
        }
        .labelsHidden()
    }
}

/// Preset due date options for quick add forms.
enum QuickDuePreset: Hashable {
    case none
    case today
    case tomorrow

    func resolvedDate(calendar: Calendar = .current) -> Date? {
        let now = Date()
        let start = calendar.startOfDay(for: now)
        switch self {
        case .none:
            return nil
        case .today:
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: start) ?? start
        case .tomorrow:
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: nextDay) ?? nextDay
        }
    }
}

/// Bridges the SwiftUI Window scene's underlying `NSWindow` to `AppDelegate`.
struct WindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                onResolve(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                onResolve(window)
            }
        }
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func hideSharedBackgroundIfAvailable() -> some ToolbarContent {
        if #available(macOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
