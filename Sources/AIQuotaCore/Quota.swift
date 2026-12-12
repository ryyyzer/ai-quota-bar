import Foundation

public enum Provider: String, CaseIterable, Sendable {
    case chatGPT, antigravity
}

public struct QuotaWindow: Codable, Equatable, Sendable {
    public let remainingPercent: Int
    public let resetsAt: Date?
}

public struct Quota: Codable, Equatable, Sendable {
    public var fiveHour: QuotaWindow?
    public var weekly: QuotaWindow?
    public var freeResetCount: Int?

    public var isEmpty: Bool { fiveHour == nil && weekly == nil }
}

public enum CollectionError: String, Error, Codable, Sendable {
    case cliMissing, launchFailed, timedOut, commandFailed, invalidResponse, noQuota

    public var message: String {
        switch self {
        case .cliMissing: "找不到 CLI"
        case .launchFailed: "无法启动 CLI"
        case .timedOut: "取数超时"
        case .commandFailed: "CLI 取数失败"
        case .invalidResponse: "额度响应格式异常"
        case .noQuota: "未返回额度窗口"
        }
    }
}

public struct ProviderSnapshot: Codable, Sendable {
    public var quota: Quota?
    public var syncedAt: Date?
    public var error: CollectionError?
}

public struct Snapshot: Codable, Sendable {
    public var chatGPT = ProviderSnapshot()
    public var antigravity = ProviderSnapshot()

    public subscript(provider: Provider) -> ProviderSnapshot {
        get { provider == .chatGPT ? chatGPT : antigravity }
        set {
            switch provider {
            case .chatGPT: chatGPT = newValue
            case .antigravity: antigravity = newValue
            }
        }
    }

    public var visibleProviders: [Provider] {
        let providers = Provider.allCases.filter { self[$0].error != .cliMissing }
        return providers.isEmpty ? Provider.allCases : providers
    }

    public var lastSync: Date? { [chatGPT.syncedAt, antigravity.syncedAt].compactMap { $0 }.max() }

    public mutating func apply(_ result: Result<Quota, CollectionError>, to provider: Provider) {
        switch result {
        case .success(let quota):
            self[provider] = ProviderSnapshot(quota: quota, syncedAt: Date())
        case .failure(let error):
            self[provider].error = error
        }
    }
}

public enum QuotaFormatting {
    static func percent(_ value: Double) -> Int {
        Int(max(0, min(100, value)).rounded())
    }

    public static func time(_ date: Date?, timeZone: TimeZone = .current) -> String {
        guard let date else { return "--" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    public static func reset(_ window: QuotaWindow, for provider: Provider) -> String {
        if window.resetsAt == nil && provider == .antigravity {
            return "满额"
        }
        return time(window.resetsAt)
    }
}

public enum QuotaCache {
    public static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AIQuotaBar/cache.json")
    }

    public static func load() -> Snapshot {
        guard let data = try? Data(contentsOf: url) else { return Snapshot() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(Snapshot.self, from: data)) ?? Snapshot()
    }

    @discardableResult
    public static func save(_ snapshot: Snapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return data
    }
}
