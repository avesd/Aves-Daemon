#if AVESD_LOCAL_PREVIEWS
import AvesdEnvironment
import CAvesdCore
import SwiftUI
import UniformTypeIdentifiers

struct LocalPreview: Identifiable {
    let id: Int
    let sample: String
    let key: String
    let title: String

    static let all: [Self] = {
        struct Label: Decodable {
            let sample: String
            let style: String?
            let variant: String?
        }
        let data = Data(String(cString: avesd_local_preview_catalog()).utf8)
        do {
            return try JSONDecoder().decode([Label].self, from: data).enumerated().map { index, label in
                let bundle = CatalogText.bundle
                let name = bundle.localizedString(forKey: "preview." + label.sample, value: nil, table: "Settings")
                let title = label.style.map { style in
                    let illustration = bundle.localizedString(forKey: "illustration." + style, value: nil, table: "Settings")
                    return SettingsText.previewVariant(name, illustration).string
                } ?? name
                return Self(id: index, sample: label.sample, key: label.sample + "/" + (label.variant ?? "random"), title: title)
            }
        } catch {
            preconditionFailure("Invalid bundled playback previews: \(error)")
        }
    }()

    func selection(holdSeconds: Int, seed: UInt64 = .random(in: .min ... .max)) -> PreviewSelection {
        let resolved = Self.all[Int(avesd_local_preview_resolve(id, seed))]
        return PreviewSelection(key: resolved.key, seed: seed, holdSeconds: holdSeconds)
    }
}

struct PreviewSelection: Codable, Equatable {
    let key: String
    let seed: UInt64
    let holdSeconds: Int

    var entry: LocalPreview? {
        LocalPreview.all.first { $0.key == key }
    }

    var parameters: String {
        SettingsText.previewSeed(String(seed)).string + " · " + SettingsText.displaySeconds(holdSeconds).string
    }
}

extension OverlayContent {
    mutating func labelAsLocalPreview() {
        caption = caption.isEmpty ? OverlayText.previewLabel.string : caption + " · " + OverlayText.previewLabel.string
        accessibility = OverlayText.previewSpoken(accessibility).string
    }
}

struct LocalPreviews: View {
    @ObservedObject var navigation: SettingsNavigation
    let holdSeconds: Int

    var body: some View {
        VStack(spacing: 0) {
            if let last = navigation.lastPreview, let entry = last.entry {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title).font(.headline)
                    Text(last.parameters)
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
                    HStack {
                        Button(SettingsText.previewReplay.string) { navigation.playPreview(last) }
                        Button(SettingsText.previewExport.string) { Task { await export(last) } }
                            .disabled(navigation.exporting != nil)
                        if navigation.exporting != nil { ProgressView().controlSize(.small) }
                    }
                    if let original = navigation.exporting ?? navigation.exportError?.selection, original != last {
                        Text((original.entry?.title ?? original.key) + " · " + original.parameters)
                            .font(.caption).textSelection(.enabled)
                    }
                    if let error = navigation.exportError {
                        Text(error.message).font(.caption).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                Divider()
            }
            ForEach(LocalPreview.all) { entry in
                let selected = navigation.lastPreview?.key == entry.key
                Button {
                    navigation.playPreview(entry.selection(holdSeconds: holdSeconds))
                } label: {
                    HStack {
                        Text(entry.title)
                        Spacer()
                        if selected { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
                        Image(systemName: "play.fill").imageScale(.small).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                Divider()
            }
        }
    }

    @MainActor private func export(_ selection: PreviewSelection) async {
        guard navigation.exporting == nil else { return }
        navigation.exporting = selection
        defer { navigation.exporting = nil }
        navigation.exportError = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = selection.key.replacingOccurrences(of: "/", with: "-") + "-\(selection.seed).gif"
        guard await panel.begin() == .OK, let url = panel.url else { return }
        do {
            try await PreviewGIF.write(selection, to: url, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        } catch {
            navigation.exportError = (selection, SettingsText.previewExportFailed(error.localizedDescription).string)
        }
    }
}
#endif
