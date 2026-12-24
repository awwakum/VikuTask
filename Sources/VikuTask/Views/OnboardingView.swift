import SwiftUI

/// First-run onboarding view for connecting to the Vikunja server with an API token.
struct OnboardingView: View {
    @Bindable var store: AppStore
    @State private var serverURL: String
    @State private var apiToken: String = ""

    init(store: AppStore) {
        self.store = store
        self._serverURL = State(initialValue: store.serverURLString)
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(Color.accentColor)

                Text(L10n.string("onboarding.title"))
                    .font(.largeTitle.bold())

                Text(L10n.string("onboarding.subtitle"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.string("onboarding.server_url"))
                        .font(.headline)
                    TextField("https://vikunja.example.com/", text: $serverURL)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.string("onboarding.api_token"))
                        .font(.headline)
                    SecureField("tk_...", text: $apiToken)
                        .textFieldStyle(.roundedBorder)
                    Text(L10n.string("onboarding.token_hint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = store.errorBannerMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }

                HStack {
                    Picker(L10n.string("settings.language"), selection: $store.language) {
                        Text(L10n.string("language.system")).tag(AppLanguage.system)
                        Text(L10n.string("language.russian")).tag(AppLanguage.russian)
                        Text(L10n.string("language.english")).tag(AppLanguage.english)
                    }
                    .frame(maxWidth: 210)

                    Spacer()

                    Button {
                        Task {
                            _ = await store.testAndConnect(serverURL: serverURL, token: apiToken)
                        }
                    } label: {
                        if store.isTestingConnection {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(L10n.string("onboarding.testing"))
                            }
                        } else {
                            Text(L10n.string("onboarding.connect_button"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(store.isTestingConnection)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .frame(maxWidth: 480)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))

            Spacer()
        }
        .padding(32)
    }
}
