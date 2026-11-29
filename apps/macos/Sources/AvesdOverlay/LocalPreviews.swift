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
}

extension OverlayContent {
    mutating func labelAsLocalPreview() {
        if caption.isEmpty { caption = OverlayText.previewLabel.string }
        accessibility = OverlayText.previewSpoken(accessibility).string
    }
}

struct LocalPreviews: View {
    let last: PreviewSelection?
    let holdSeconds: Int
    let play: (PreviewSelection) -> Void
    @State private var exporting = false
    @State private var exportError: String?

    var body: some View {
        LazyVStack(spacing: 0) {
            if let last, let entry = last.entry {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title).font(.headline)
                    Text(SettingsText.previewSeed(String(last.seed)).string)
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
                    HStack {
                        Button(SettingsText.previewReplay.string) { play(last) }
                        Button(SettingsText.previewExport.string) { Task { await export(last) } }
                            .disabled(exporting)
                        if exporting { ProgressView().controlSize(.small) }
                    }
                    if let exportError { Text(exportError).font(.caption).textSelection(.enabled) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                Divider()
            }
            ForEach(LocalPreview.all) { entry in
                Button { play(entry.selection(holdSeconds: holdSeconds)) } label: {
                    HStack {
                        Text(entry.title)
                        Spacer()
                        Image(systemName: "play.fill").imageScale(.small).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }

    @MainActor private func export(_ selection: PreviewSelection) async {
        guard !exporting else { return }
        exporting = true
        defer { exporting = false }
        exportError = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = selection.key.replacingOccurrences(of: "/", with: "-") + "-\(selection.seed).gif"
        guard await panel.begin() == .OK, let url = panel.url else { return }
        do {
            try await PreviewGIF.write(selection, to: url, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        } catch {
            exportError = SettingsText.previewExportFailed(error.localizedDescription).string
        }
    }
}
#endif
