#if AVESD_LOCAL_PREVIEWS
import AvesdEnvironment
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum PreviewGIF {
    private static let tickMS = 40

    static func run(arguments: [String]) async throws {
        if arguments == ["--list"] {
            LocalPreview.all.forEach { print($0.key) }
            return
        }
        guard (3...4).contains(arguments.count),
              let seed = UInt64(arguments[1]),
              let entry = LocalPreview.all.first(where: { $0.key == arguments[0] || $0.sample == arguments[0] }) else {
            throw ExportFailure("Usage: --export-preview SAMPLE[/VARIANT] SEED OUTPUT.gif [HOLD_SECONDS], or --export-preview --list")
        }
        let hold = arguments.count == 4 ? Int(arguments[3]) : 5
        guard let hold, DaemonPreferences.durations.contains(hold) else {
            throw ExportFailure("Hold duration must be one of \(DaemonPreferences.durations) seconds.")
        }
        let selection = entry.selection(holdSeconds: hold, seed: seed)
        let url = URL(fileURLWithPath: arguments[2])
        BrandTypography.registerBundledFonts()
        try await write(selection, to: url, reduced: false)
        print("\(selection.key)  \(seed)  \(url.path)")
    }

    static func write(_ selection: PreviewSelection, to url: URL, reduced: Bool) async throws {
        let session = OverlaySession()
        let start = ContinuousClock.now
        guard let entry = selection.entry,
              session.play(.preview(entry), reduced: reduced, duration: TimeInterval(selection.holdSeconds),
                           seed: selection.seed, at: start) else {
            throw ExportFailure(SettingsText.previewUnavailable.string)
        }

        // Lay out localized text before sampling any gesture that follows its separators.
        if session.textLayoutID != nil { _ = try render(session) }
        var changed = true
        let observation = session.$frame.sink { _ in changed = true }
        defer { observation.cancel() }
        var frames: [(image: CGImage, ticks: Int)] = []
        for tick in 0... {
            let alive = session.advance(to: start + .milliseconds(tick * tickMS), pointer: CGPoint(x: -1, y: -1))
            if changed {
                let image = try autoreleasepool { try render(session) }
                frames.append((image, 1))
                changed = false
            } else {
                frames[frames.count - 1].ticks += 1
            }
            if !alive { break }
            if tick.isMultiple(of: 6) {
                try Task.checkCancellation()
                await Task.yield()
            }
        }

        let data = NSMutableData()
        guard let gif = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw ExportFailure(SettingsText.previewEncodingError.string)
        }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for frame in frames {
            let delay = Double(frame.ticks * tickMS) / 1000
            CGImageDestinationAddImage(gif, frame.image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        guard CGImageDestinationFinalize(gif) else { throw ExportFailure(SettingsText.previewEncodingError.string) }
        try (data as Data).write(to: url, options: .atomic)
    }

    static func render(_ session: OverlaySession) throws -> CGImage {
        let width = OverlayLayout.panelSize.width
        // The moored boat and lighthouse shadow reach below the resting summary.
        // Keep one top-aligned crop through the gesture, hold and dismissal.
        let height: CGFloat = 96
        let view = OverlayView(state: session)
            .frame(width: width, height: height, alignment: .topLeading)
            .clipped()
            .background(Color(red: 0.09, green: 0.13, blue: 0.16))
            .environment(\.displayScale, 2)
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw ExportFailure(SettingsText.previewRenderError.string) }
        return image
    }
}

private struct ExportFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
#endif
