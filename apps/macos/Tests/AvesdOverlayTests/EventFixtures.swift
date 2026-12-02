import Foundation

func eventFixture(_ name: String) throws -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../..", directoryHint: .isDirectory)
    let fixtures = root.appending(path: "crates/avesd-events/fixtures", directoryHint: .isDirectory)
    let snapshot = fixtures.appending(path: "public/\(name).json")
    if FileManager.default.fileExists(atPath: snapshot.path) {
        return try Data(contentsOf: snapshot)
    }
    return try Data(contentsOf: fixtures.appending(path: "\(name).json"))
}
