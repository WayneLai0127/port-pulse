import SwiftUI

struct LoginItemView: View {
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Open at login", isOn: Binding(get: { loginItem.status != .off }, set: loginItem.setOn))
                .disabled(loginItem.unavailable != nil)
                .accessibilityIdentifier("openAtLogin")
            if let unavailable = loginItem.unavailable {
                caption(unavailable).foregroundStyle(.secondary)
            } else if let error = loginItem.error {
                caption(error).foregroundStyle(.red)
            } else if loginItem.status == .needsApproval {
                caption("macOS needs your approval first.").foregroundStyle(.secondary)
                Button("Open Login Items…", action: loginItem.openSettings)
                    .controlSize(.small)
                    .accessibilityIdentifier("openLoginItems")
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(.caption).fixedSize(horizontal: false, vertical: true)
    }
}
