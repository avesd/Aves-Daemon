import SwiftUI

struct SettingsRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(label)
                Spacer(minLength: 8)
                content()
            }
            .padding(.vertical, 12)
            Divider()
        }
    }
}

struct SettingsToggleRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(label: label) {
            Toggle(label, isOn: $isOn)
                .labelsHidden().toggleStyle(.switch)
        }
    }
}
