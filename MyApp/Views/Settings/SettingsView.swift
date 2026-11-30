import SwiftUI
#if os(macOS)
import AppKit
#endif

struct SettingsView: View {
    @Bindable var store: ApalagiPresenter

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Sync", isOn: $store.syncEnabled)
                    Text("Keep your todos and notes in sync with your own server.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    TextField("Worker URL", text: $store.workerURL)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        #endif
                    SecureField("Token", text: $store.token)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                    SecureField("Secret key", text: $store.syncSecret)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                } header: {
                    Text("Server")
                } footer: {
                    Text("Enter the full HTTPS endpoint, including /sync, and the access token from your Worker. The optional secret key is sent in the X-Sync-Secret header; configure your Worker to require and validate it. Sync runs automatically after changes and when you open the app. You can also tap Sync Now.")
                }

                Section("Sync Status") {
                    HStack {
                        Text(store.status.isEmpty ? (store.syncEnabled ? "Ready to sync when you are." : "Sync is off. Your items stay on this device.") : store.status)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if store.syncing {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    if let lastSynced = store.lastSynced {
                        LabeledContent("Last synced", value: lastSynced.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await store.sync() }
                    }
                    .disabled(!store.syncEnabled || store.syncing)
                }

                #if os(macOS)
                Section {
                    Button("Quit Apalagi") { NSApplication.shared.terminate(nil) }
                }
                #endif
            }
            .navigationTitle("Settings")
        }
    }
}
