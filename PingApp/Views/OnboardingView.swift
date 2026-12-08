import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var teamCode = ""

    private var canStart: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !teamCode.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ping your teammates with an emoji. It rings on their Mac until they click it.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Your name").font(.caption).foregroundStyle(.secondary)
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Team code").font(.caption).foregroundStyle(.secondary)
                TextField("e.g. design-crew", text: $teamCode)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(start)
                Text("Everyone who enters the same code can see and ping each other.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Start", action: start)
                .buttonStyle(.borderedProminent)
                .disabled(!canStart)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .onAppear {
            if name.isEmpty { name = model.name }
            if teamCode.isEmpty { teamCode = model.teamCode }
        }
    }

    private func start() {
        guard canStart else { return }
        model.updateProfile(name: name, teamCode: teamCode)
    }
}
