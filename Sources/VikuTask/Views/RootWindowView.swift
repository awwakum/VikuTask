import SwiftUI

/// Root container switching between Onboarding and the main split-view workspace.
struct RootWindowView: View {
    @Bindable var store: AppStore
    let appDelegate: AppDelegate

    var body: some View {
        Group {
            if store.isConfigured {
                MainWindowView(store: store)
            } else {
                OnboardingView(store: store)
            }
        }
        .background(
            WindowAccessor { window in
                appDelegate.attachMainWindowDelegate(window)
            }
        )
        .sheet(item: $store.projectSheetMode) { mode in
            ProjectSheetView(store: store, mode: mode)
        }
    }
}
