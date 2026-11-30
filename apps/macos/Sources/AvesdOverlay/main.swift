import AvesdEnvironment
import Foundation

#if AVESD_LOCAL_PREVIEWS
if let flag = CommandLine.arguments.firstIndex(of: "--export-preview") {
    let arguments = Array(CommandLine.arguments.dropFirst(flag + 1))
    Task { @MainActor in
        do {
            try await PreviewGIF.run(arguments: arguments)
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(EXIT_FAILURE)
        }
    }
    RunLoop.main.run()
    exit(EXIT_FAILURE)
}
#endif

private let environment = AppEnvironment()
do {
    try runOverlayApplication(environment: environment)
} catch {
    NSLog("Could not start %@: %@", environment.channel.appName, error.localizedDescription)
    exit(EXIT_FAILURE)
}
