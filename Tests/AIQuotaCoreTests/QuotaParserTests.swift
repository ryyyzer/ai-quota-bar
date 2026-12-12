import Foundation
import Testing
@testable import AIQuotaCore

@Test func codexWeeklyOnly() throws {
    let reply = Data("""
        {"jsonrpc":"2.0","id":2,"result":{"rateLimits":{
            "primary":{"usedPercent":79,"windowDurationMins":10080,"resetsAt":1797397173},
            "secondary":null
        }}}
        """.utf8)
    #expect(QuotaParser.isRateLimitsResponse(reply))
    #expect(!QuotaParser.isRateLimitsResponse(Data(#"{"id":1,"result":{}}"#.utf8)))
    let quota = try QuotaParser.codex(reply)
    #expect(quota.fiveHour == nil)
    #expect(quota.weekly?.remainingPercent == 21)
    #expect(quota.weekly?.resetsAt == Date(timeIntervalSince1970: 1797397173))
    #expect(quota.freeResetCount == nil)
}

@Test(arguments: [0, 1])
func codexParsesFreeResetCount(_ count: Int) throws {
    let reply = Data("""
        {"id":2,"result":{
            "rateLimits":{"primary":{"usedPercent":79,"windowDurationMins":10080}},
            "rateLimitResetCredits":{"availableCount":\(count)}
        }}
        """.utf8)
    let quota = try QuotaParser.codex(reply)
    #expect(quota.freeResetCount == count)
    #expect(quota.weekly?.remainingPercent == 21)
    #expect(try JSONDecoder().decode(Quota.self, from: JSONEncoder().encode(quota)) == quota)
}

@Test func cacheWithoutFreeResetCountStillDecodes() throws {
    let cache = Data("""
        {"chatGPT":{"quota":{"weekly":{"remainingPercent":21}}},"antigravity":{}}
        """.utf8)
    let snapshot = try JSONDecoder().decode(Snapshot.self, from: cache)
    let quota = try #require(snapshot.chatGPT.quota)
    #expect(quota.weekly?.remainingPercent == 21)
    #expect(quota.freeResetCount == nil)
}

@Test func codexClassifiesBothWindowsByDuration() throws {
    let reply = Data("""
        {"id":2,"result":{"rateLimits":{
            "primary":{"usedPercent":12.5,"windowDurationMins":1440},
            "secondary":{"usedPercent":98.2,"windowDurationMins":600,"resetsAt":1797397173}
        }}}
        """.utf8)
    let quota = try QuotaParser.codex(reply)
    #expect(quota.fiveHour?.remainingPercent == 2)
    #expect(quota.weekly?.remainingPercent == 88)
    #expect(quota.weekly?.resetsAt == nil)
}

@Test func antigravityIgnoresClaudeAndGPTEvenWithMatchingBuckets() throws {
    let reply = Data("""
        {"command":{"data":{"groups":[
            {"name":"Gemini Models","buckets":[
                {"id":"gemini-5h","remaining_fraction":0.984},
                {"window":"weekly","remaining_fraction":0.873,"reset_time":"2026-12-16T09:43:00.125Z"}
            ]},
            {"name":"Claude and GPT models","buckets":[
                {"window":"5h","remaining_fraction":0.11},
                {"id":"gemini-weekly","remaining_fraction":0.22}
            ]}
        ]}}}
        """.utf8)
    let quota = try QuotaParser.antigravity(reply)
    #expect(quota.fiveHour?.remainingPercent == 98)
    #expect(quota.weekly?.remainingPercent == 87)
    let reset = try #require(quota.weekly?.resetsAt)
    #expect(QuotaFormatting.time(reset, timeZone: try #require(TimeZone(secondsFromGMT: 0))) == "12-16 09:43")
    #expect(reset.timeIntervalSince1970.truncatingRemainder(dividingBy: 1) == 0.125)
}

@Test func antigravityFindsGeminiByIDAndShowsFullWithoutReset() throws {
    let reply = Data("""
        {"command":{"data":{"groups":[
            {"name":"Models","buckets":[
                {"id":"gemini-weekly","remaining_fraction":1},
                {"window":"5h","remaining_fraction":1,"reset_time":"2026-12-16T09:43:00Z"}
            ]}
        ]}}}
        """.utf8)
    let quota = try QuotaParser.antigravity(reply)
    let weekly = try #require(quota.weekly)
    #expect(weekly.remainingPercent == 100)
    #expect(weekly.resetsAt == nil)
    #expect(QuotaFormatting.reset(weekly, for: .antigravity) == "满额")
    #expect(quota.fiveHour?.resetsAt != nil)
}

@Test func percentageRoundingAndTimeZone() throws {
    #expect(QuotaFormatting.percent(-1) == 0)
    #expect(QuotaFormatting.percent(101) == 100)
    #expect(QuotaFormatting.percent(20.5) == 21)
    #expect(QuotaFormatting.time(nil) == "--")
    let zone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    #expect(QuotaFormatting.time(Date(timeIntervalSince1970: 0), timeZone: zone) == "01-01 08:00")
}

@Test func failedRefreshRetainsOnlyTheLastSuccessfulQuota() throws {
    var snapshot = Snapshot()
    let quota = try QuotaParser.codex(Data("""
        {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":79,"windowDurationMins":10080}}}}
        """.utf8))
    snapshot.apply(.success(quota), to: .chatGPT)
    let last = try #require(snapshot.chatGPT.syncedAt)
    snapshot.apply(.failure(.timedOut), to: .chatGPT)
    #expect(snapshot.chatGPT.error == .timedOut)
    #expect(snapshot.chatGPT.quota == quota)
    #expect(snapshot.lastSync == last)
    #expect(snapshot.antigravity.quota == nil)
}

@Test func visibleProvidersWithBothCLIs() {
    #expect(Snapshot().visibleProviders == [.chatGPT, .antigravity])
}

@Test func visibleProvidersWithOnlyCodex() {
    var snapshot = Snapshot()
    snapshot.apply(.failure(.cliMissing), to: .antigravity)
    #expect(snapshot.visibleProviders == [.chatGPT])
}

@Test func visibleProvidersWithOnlyAntigravity() {
    var snapshot = Snapshot()
    snapshot.apply(.failure(.cliMissing), to: .chatGPT)
    #expect(snapshot.visibleProviders == [.antigravity])
}

@Test func visibleProvidersWithNeitherCLIShowBothErrors() {
    var snapshot = Snapshot()
    snapshot.apply(.failure(.cliMissing), to: .chatGPT)
    snapshot.apply(.failure(.cliMissing), to: .antigravity)
    #expect(snapshot.visibleProviders == [.chatGPT, .antigravity])
}

@Test func visibleProvidersKeepTemporaryFailures() {
    var snapshot = Snapshot()
    snapshot.apply(.failure(.timedOut), to: .chatGPT)
    #expect(snapshot.visibleProviders == [.chatGPT, .antigravity])
    snapshot.apply(.failure(.cliMissing), to: .antigravity)
    #expect(snapshot.visibleProviders == [.chatGPT])
}
