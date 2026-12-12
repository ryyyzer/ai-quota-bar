import Foundation

enum QuotaParser {
    private struct RPC: Decodable {
        struct Payload: Decodable {
            struct Limits: Decodable {
                struct Window: Decodable {
                    let usedPercent: Double
                    let windowDurationMins: Int?
                    let resetsAt: Double?
                }
                let primary: Window?
                let secondary: Window?
            }
            struct ResetCredits: Decodable {
                let availableCount: Int?
            }
            let rateLimits: Limits?
            let rateLimitResetCredits: ResetCredits?
        }
        let id: Int
        let result: Payload?
    }

    private struct Usage: Decodable {
        struct Command: Decodable {
            struct Payload: Decodable {
                struct Group: Decodable {
                    struct Bucket: Decodable {
                        let id: String?
                        let window: String?
                        let remainingFraction: Double?
                        let resetTime: String?
                    }
                    let name: String?
                    let buckets: [Bucket]?

                    private enum CodingKeys: String, CodingKey { case name, buckets }

                    init(from decoder: any Decoder) throws {
                        let values = try decoder.container(keyedBy: CodingKeys.self)
                        name = try? values.decode(String.self, forKey: .name)
                        if name?.localizedCaseInsensitiveContains("Claude and GPT models") == true {
                            buckets = nil
                        } else {
                            buckets = try? values.decode([Bucket].self, forKey: .buckets)
                        }
                    }
                }
                let groups: [Group]
            }
            let data: Payload
        }
        let command: Command
    }

    static func isRateLimitsResponse(_ line: Data) -> Bool {
        struct Header: Decodable { let id: Int }
        return (try? JSONDecoder().decode(Header.self, from: line).id) == 2
    }

    static func codex(_ line: Data) throws -> Quota {
        guard let response = try? JSONDecoder().decode(RPC.self, from: line), response.id == 2 else {
            throw CollectionError.invalidResponse
        }
        guard let payload = response.result else { throw CollectionError.commandFailed }
        var quota = Quota(freeResetCount: payload.rateLimitResetCredits?.availableCount)
        for item in [payload.rateLimits?.primary, payload.rateLimits?.secondary].compactMap({ $0 }) {
            guard let duration = item.windowDurationMins else { continue }
            let window = QuotaWindow(
                remainingPercent: QuotaFormatting.percent(100 - item.usedPercent),
                resetsAt: item.resetsAt.map(Date.init(timeIntervalSince1970:))
            )
            switch duration {
            case ...600: quota.fiveHour = window
            case 1440...: quota.weekly = window
            default: break
            }
        }
        guard !quota.isEmpty else { throw CollectionError.noQuota }
        return quota
    }

    static func antigravity(_ data: Data) throws -> Quota {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let usage = try? decoder.decode(Usage.self, from: data) else {
            throw CollectionError.invalidResponse
        }

        let formatter = ISO8601DateFormatter()
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions.insert(.withFractionalSeconds)

        var quota = Quota()
        for group in usage.command.data.groups {
            let name = group.name ?? ""
            guard let buckets = group.buckets else { continue }
            guard name.localizedCaseInsensitiveContains("Gemini") ||
                    buckets.contains(where: { $0.id?.hasPrefix("gemini-") == true }) else { continue }

            for bucket in buckets {
                guard let fraction = bucket.remainingFraction else { continue }
                let window = QuotaWindow(
                    remainingPercent: QuotaFormatting.percent(fraction * 100),
                    resetsAt: bucket.resetTime.flatMap {
                        formatter.date(from: $0) ?? fractionalFormatter.date(from: $0)
                    }
                )
                switch (bucket.id, bucket.window) {
                case ("gemini-5h", _), (_, "5h"): quota.fiveHour = window
                case ("gemini-weekly", _), (_, "weekly"): quota.weekly = window
                default: break
                }
            }
        }
        guard !quota.isEmpty else { throw CollectionError.noQuota }
        return quota
    }
}
