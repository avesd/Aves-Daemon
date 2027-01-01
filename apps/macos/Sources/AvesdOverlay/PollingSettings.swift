import AvesdEnvironment
import SwiftUI

struct PollingSettings: View {
    @ObservedObject var preferences: DaemonPreferences
    @State private var raisedMaximum: Int?

    private func binding<Value>(_ key: WritableKeyPath<PollingPolicy, Value>) -> Binding<Value> {
        Binding(get: { preferences.polling[keyPath: key] }, set: { value in
            var policy = preferences.polling
            policy[keyPath: key] = value
            raisedMaximum = policy.base > policy.maximum ? policy.base : nil
            preferences.setPolling(policy)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            minutes(SettingsText.rhythmBase.string, value: binding(\.base))
            SettingsToggleRow(label: SettingsText.rhythmExtend.string, isOn: binding(\.increasesAfterPlayback))
            if preferences.polling.increasesAfterPlayback {
                minutes(SettingsText.rhythmStep.string, value: binding(\.step))
                minutes(SettingsText.rhythmMaximum.string, value: binding(\.maximum),
                        range: preferences.polling.base...PollingPolicy.minutes.upperBound)
            }
            if let raisedMaximum, preferences.polling.increasesAfterPlayback {
                Text(SettingsText.rhythmRaised(raisedMaximum).string)
                    .font(.callout).foregroundStyle(.secondary)
            }
            intervalPreview.padding(.top, 22)
        }
    }

    private var intervalPreview: some View {
        let policy = preferences.polling
        let second = policy.nextInterval(after: policy.base, played: true)
        let intervals = [policy.base, second, policy.nextInterval(after: second, played: true)]
        let labels = [SettingsText.rhythmInitial, SettingsText.rhythmAfterOne, SettingsText.rhythmAfterTwo]
        return VStack(alignment: .leading, spacing: 12) {
            Text(SettingsText.rhythmPreview.string).font(.headline)
            HStack(spacing: 12) {
                ForEach(intervals.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(labels[index].string).font(.caption)
                        GeometryReader { geometry in
                            Capsule().fill(.tint)
                                .frame(width: max(2, geometry.size.width * CGFloat(intervals[index]) / CGFloat(intervals[2])))
                        }
                        .frame(height: 4)
                        Text(SettingsText.rhythmMinutes(intervals[index]).string).monospacedDigit()
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 130, alignment: .leading)
                }
            }
            if policy.increasesAfterPlayback {
                Text(SettingsText.rhythmReset.string)
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func minutes(_ label: String, value: Binding<Int>,
                         range: ClosedRange<Int> = PollingPolicy.minutes) -> some View {
        MinuteField(label: label, value: value, range: range)
    }
}

private struct MinuteField: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var draft: String?
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        SettingsRow(label: label) {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    TextField(label, text: Binding(get: { draft ?? String(value) }, set: { draft = $0; invalid = false }))
                        .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 56)
                        .focused($focused)
                        .onSubmit(commit)
                        .onChange(of: focused) { if !$0 { commit() } }
                    Text(SettingsText.rhythmMinuteUnit.string).foregroundStyle(.secondary)
                    Stepper(label, value: $value, in: range).labelsHidden()
                }
                if invalid {
                    Text(SettingsText.rhythmRange(range.lowerBound, range.upperBound).string)
                        .font(.callout).foregroundStyle(.red)
                }
            }
            .onChange(of: value) { _ in draft = nil; invalid = false }
        }
    }

    private func commit() {
        guard let draft else { return }
        guard let number = Int(draft.trimmingCharacters(in: .whitespaces)), range.contains(number) else {
            invalid = true
            return
        }
        self.draft = nil
        invalid = false
        value = number
    }
}
