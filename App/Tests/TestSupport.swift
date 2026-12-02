import CryptoKit
import Foundation
import XCTest
@testable import ToolsmithKit

/// Tests that check text ask for it in English, so they pass whatever language the Mac runs in.
let english = Locale(identifier: "en_US")

func tempFile(_ name: String = "file.json") -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("app-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent(name)
}

/// The snippets' cipher in tests, with a fixed key so a store opened again reads what it saved.
let snippetCipher = ClipCipher(key: SymmetricKey(data: Data(repeating: 7, count: 32)), purpose: "snippets")

struct StubSource: CommandSource {
    let list: [Command]
    func commands() -> [Command] { list }
}

/// Collects the ids of the commands that ran.
final class RunLog {
    var ids: [String] = []
}

enum Fixture {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let window = CommandSection(id: "window", title: "화면 나누기", order: 0)
    static let apps = CommandSection(id: "apps", title: "앱", order: 10)

    static func command(_ id: String, _ title: String, _ section: CommandSection, keywords: [String] = [], log: RunLog) -> Command {
        Command(id: id, title: title, subtitle: nil, keywords: keywords, section: section,
                icon: .symbol("circle"), hotkeyID: nil, run: { log.ids.append(id) })
    }

    static func commands(log: RunLog) -> [Command] {
        [
            command("window.left-half", "왼쪽 절반", window, log: log),
            command("window.left-third", "왼쪽 3분의 1", window, log: log),
            command("app:slack", "Slack", apps, keywords: ["슬랙"], log: log),
            command("app:safari", "Safari", apps, log: log),
        ]
    }
}
