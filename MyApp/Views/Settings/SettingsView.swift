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
                    Text("Sync your todos with your server. Notes stay on this device.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    TextField("Base URL", text: $store.workerURL)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        #endif
                    SecureField("TODO_WRITE_KEY", text: $store.token)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                } header: {
                    Text("Server")
                } footer: {
                    Text("Enter your HTTPS base URL and TODO_WRITE_KEY. The same key is used for reads and writes and is stored in Keychain. Sync runs after changes and when you open the app. Todo titles and completion sync; notes stay on this device.")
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
