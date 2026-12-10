import SwiftUI

struct MenuContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderView()
            Divider()
            Group {
                if !model.isOnboarded {
                    OnboardingView()
                } else if model.showingSettings {
                    SettingsView()
                } else {
                    MainView()
                }
            }
            .padding(12)
            Divider()
            FooterView()
        }
        .frame(width: 340)
    }
}

private struct HeaderView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ping").font(.headline)
                    if model.isOnboarded {
                        Text("\(model.name) · team “\(model.teamCode)”")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if model.isOnboarded {
                    Toggle("Do Not Disturb", isOn: $model.manualDND)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.caption)
                        .help("Queue incoming pings silently")
                }
            }
            if model.isOnboarded {
                StatusLine()
            }
        }
        .padding(12)
    }
}

private struct StatusLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.systemFocused {
                Label("Focus is on. Pings arrive silently.", systemImage: "moon.fill")
                    .foregroundStyle(.indigo)
            } else if model.manualDND {
                Label("Do Not Disturb. Pings arrive silently.", systemImage: "moon.fill")
                    .foregroundStyle(.indigo)
            } else {
                Label("Available", systemImage: "circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .font(.caption)
    }
}

private struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .failed(let message) = model.transportState {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if !model.inbox.isEmpty {
                InboxView()
                Divider()
            }

            Text("Teammates on this network")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            if model.peers.isEmpty {
                EmptyPeersView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.peers) { peer in
                            PeerRow(peer: peer)
                            if peer.id != model.peers.last?.id { Divider() }
                        }
                    }
                }
                .frame(maxHeight: 320)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct EmptyPeersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 4) {
                Text("Looking for teammates…")
                Text("They need Ping open on the same network with team code “\(model.teamCode)”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct FooterView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppUpdater.self) private var updater

    var body: some View {
        HStack {
            if model.isOnboarded {
                Button {
                    model.showingSettings.toggle()
                } label: {
                    Label(model.showingSettings ? "Back" : "Settings",
                          systemImage: model.showingSettings ? "chevron.left" : "gearshape")
                }
            }
            Spacer()
            if let version = updater.availableVersion {
                Button("Update to \(version)…") { updater.checkForUpdates() }
                    .foregroundStyle(Color.accentColor)
                Spacer()
            }
            Button("Quit Ping") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
