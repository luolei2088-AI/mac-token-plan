import XCTest
@testable import mac_token_plan

final class AntigravityTests: XCTestCase {
    func testGroupedQuotaAndMissingWindows() throws {
        let data = Data(#"""
        {"response":{"groups":[
          {"displayName":"Gemini Models","buckets":[
            {"bucketId":"gemini-weekly","window":"weekly","remainingFraction":0.4,"resetTime":"2026-12-14T07:22:04Z"},
            {"bucketId":"gemini-5h","window":"5h","remainingFraction":1}]},
          {"displayName":"Claude and GPT models","buckets":[
            {"window":"weekly","remaining":{"remainingFraction":0.5},"resetTime":"2026-12-17T07:38:04.123Z"}]}
        ]}}
        """#.utf8)
        let buckets = try AntigravityProvider.parse(data)
        XCTAssertEqual(buckets.count, 3)
        XCTAssertEqual(buckets.map(\.label), ["7天", "5小时", "7天"])
        XCTAssertEqual(buckets[0].percent, 0.6, accuracy: 0.00001)
        XCTAssertEqual(buckets[1].percent, 0)
        XCTAssertNil(buckets[1].resetTime)
        XCTAssertNotNil(buckets[2].resetTime)
        XCTAssertEqual(Set(buckets.map(\.id)).count, 3)
    }

    func testDetailGroupsRetainModelNames() throws {
        let data = Data(#"""
        {"response":{"groups":[{"displayName":"Gemini Models",
          "description":"Models within this group: Gemini Pro, Gemini Flash",
          "buckets":[{"window":"weekly","remainingFraction":0.4}]}]}}
        """#.utf8)
        let detail = try AntigravityProvider.parseDetails(data)
        XCTAssertEqual(detail.groups.count, 1)
        XCTAssertEqual(detail.groups[0].models, ["Gemini Pro", "Gemini Flash"])
        XCTAssertEqual(detail.groups[0].buckets[0].label, "7天")
    }

    func testLegacyQuotaAndInvalidData() throws {
        let data = Data(#"""
        {"userStatus":{"cascadeModelConfigData":{"clientModelConfigs":[
          {"label":"Claude","quotaInfo":{"remainingFraction":0,"resetTime":"2026-12-14T07:22:04Z"}},
          {"label":"Unavailable","quotaInfo":{}},
          {"label":"Invalid","quotaInfo":{"remainingFraction":1.5}},
          {"label":"Boolean","quotaInfo":{"remainingFraction":true}}
        ]}}}
        """#.utf8)
        let buckets = try AntigravityProvider.parse(data)
        XCTAssertEqual(buckets.count, 1)
        XCTAssertEqual(buckets[0].percent, 1)
        XCTAssertEqual(buckets[0].source, "Claude")
        for text in ["{}", #"{"response":{"groups":[]}}"#, "not json"] {
            XCTAssertThrowsError(try AntigravityProvider.parse(Data(text.utf8)))
        }
    }

    func testDiscoveryAndFlagParsing() {
        let listing = """
        123 /Applications/Antigravity.app/Contents/Resources/language_server --csrf_token=example
        456 /Applications/Other.app/language_server --app_data_dir other
        789 /bin/echo language_server antigravity
        """
        let candidates = AntigravityLocalClient.candidates(listing)
        XCTAssertEqual(candidates.map { $0.0 }, ["123"])
        XCTAssertEqual(AntigravityLocalClient.flag("--csrf_token", in: candidates[0].1), "example")
        XCTAssertEqual(AntigravityLocalClient.flag("ANTIGRAVITY_SERVER_CSRF_TOKEN", in: "server ANTIGRAVITY_SERVER_CSRF_TOKEN=sample"), "sample")
        XCTAssertNil(AntigravityLocalClient.flag("--csrf_token", in: "--extension_server_csrf_token other"))
    }

    @MainActor
    func testPlatformRegistration() {
        XCTAssertNotNil(AppSettings.allPlatforms.first { $0.id == "antigravity" && $0.toggle == \.enabledAntigravity })
    }

    func testLiveLocalQuotaWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment["TEST_ANTIGRAVITY_LIVE"] == "1" else {
            throw XCTSkip("Opt-in read-only local Antigravity integration check")
        }
        let buckets = try await AntigravityProvider().fetchQuota()
        XCTAssertFalse(buckets.isEmpty)
        XCTAssertEqual(Set(buckets.map(\.id)).count, buckets.count)
        print("Antigravity live quota: " + buckets.map { "\($0.displayLabel) 已用 \(Int($0.percent * 100))%" }.joined(separator: ", "))
    }
}
