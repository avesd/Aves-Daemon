#if AVESD_LOCAL_PREVIEWS
import AvesdEnvironment
import CAvesdCore
import SwiftUI

struct LocalPreview: Identifiable {
    let id: Int
    let title: String

    static let all: [Self] = {
        struct Label: Decodable {
            let sample: String
            let style: String?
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
                return Self(id: index, title: title)
            }
        } catch {
            preconditionFailure("Invalid bundled playback previews: \(error)")
        }
    }()
}

extension OverlayContent {
    mutating func labelAsLocalPreview() {
        if caption.isEmpty { caption = OverlayText.previewLabel.string }
        accessibility = OverlayText.previewSpoken(accessibility).string
    }
}

struct LocalPreviews: View {
    let play: (LocalPreview) -> Void

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(LocalPreview.all) { entry in
                Button { play(entry) } label: {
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
}
#endif
