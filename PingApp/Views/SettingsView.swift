import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var teamCode = ""
    @State private var emojis = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var previewRinger = Ringer()

    private var profileChanged: Bool {
        name != model.name || teamCode != model.teamCode
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            section("Profile") {
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                TextField("Team code", text: $teamCode).textFieldStyle(.roundedBorder)
                Button("Save") { model.updateProfile(name: name, teamCode: teamCode) }
                    .disabled(!profileChanged || name.isEmpty || teamCode.isEmpty)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            section("Quick emojis") {
                TextField("👋☕️🍕", text: $emojis)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: emojis) { _, value in model.quickEmojiString = value }
                Text("Up to 8. Press ⌃⌘Space for the emoji picker.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            section("Ringtone") {
                HStack {
                    Picker("Ringtone", selection: $model.soundName) {
                        ForEach(Ringer.availableSounds, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    Button {
                        previewRinger.preview(sound: model.soundName)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .help("Preview")
                }
            }

            section("Focus") {
                Text(model.focusAvailability.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.focusAvailability == .unknown {
                    Button("Allow Focus detection") { model.requestFocusAccess() }
                }
            }

            Toggle("Open Ping at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
            if let loginError {
                Text(loginError).font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear {
            name = model.name
            teamCode = model.teamCode
            emojis = model.quickEmojiString
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
