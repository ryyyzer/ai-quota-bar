import Foundation

enum LaunchAtLogin {
    private static let label = "com.aiquotabar.app"
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(label).plist")

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            let agent: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-g", "-a", Bundle.main.bundlePath],
                "LimitLoadToSessionType": "Aqua",
                "RunAtLoad": true
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0)
            if (try? Data(contentsOf: url)) == data { return }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } else if isEnabled {
            try FileManager.default.removeItem(at: url)
        }
    }
}
