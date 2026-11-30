import Darwin
import Foundation

@MainActor
private final class StandardInput {
    private let server: MCPServer
    private let lineLimit = 1024 * 1024
    private var buffer = [UInt8](repeating: 0, count: 16 * 1024)
    private var line = Data()
    private var discarding = false

    init(server: MCPServer) { self.server = server }

    func readAvailable() {
        let count = buffer.withUnsafeMutableBytes { Darwin.read(STDIN_FILENO, $0.baseAddress, $0.count) }
        if count <= 0 {
            if count < 0 && (errno == EINTR || errno == EAGAIN) { return }
            server.stop()
            exit(count == 0 ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        var start = 0
        while start < count {
            let end = buffer[start..<count].firstIndex(of: 0x0a) ?? count
            if !discarding {
                if end - start > lineLimit - line.count {
                    discarding = true
                } else {
                    line.append(contentsOf: buffer[start..<end])
                }
            }
            guard end < count else { return }
            if discarding { server.oversizedMessage() } else { server.receive(line) }
            line.removeAll(keepingCapacity: true)
            discarding = false
            start = end + 1
        }
    }
}

guard CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--connection" else {
    FileHandle.standardError.write(Data("Usage: avesd-mcp --connection <connection-file>\n".utf8))
    exit(EX_USAGE)
}
let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let version = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
let server = MCPServer(client: DaemonClient(connectionFile: URL(fileURLWithPath: CommandLine.arguments[2])), version: version)
private let input = StandardInput(server: server)
let source = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
source.setEventHandler { MainActor.assumeIsolated { input.readAvailable() } }
source.resume()
dispatchMain()
