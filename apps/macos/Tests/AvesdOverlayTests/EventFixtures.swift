import Foundation

func eventFixture(_ name: String) throws -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../..", directoryHint: .isDirectory)
    return try Data(contentsOf: root.appending(path: "crates/avesd-events/fixtures/\(name).json"))
}
