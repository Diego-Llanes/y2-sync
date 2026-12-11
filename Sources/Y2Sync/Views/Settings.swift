import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @AppStorage("keepBackups") private var keepBackups = false
    @AppStorage("verifySync") private var verify = true

    var body: some View {
        Form {
            Section {
                Toggle("Check each song after adding it", isOn: $verify)
            } footer: { Text("Reads every song back from the Y2 to be sure it arrived whole. Slower, but safer.").foregroundStyle(.secondary) }
            Section {
                Toggle("Keep backups when saving changes", isOn: $keepBackups)
            } footer: { Text("Keeps a copy of each original on this Mac. Backups can take up a lot of space.").foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
