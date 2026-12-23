import Testing
@testable import ActivityCore

@Suite("Quick search")
struct QuickSearchTests {
    @Test func betterMatchesRankHigher() throws {
        let exact = try #require(QuickSearch.score("cpu", in: "CPU"))
        let prefix = try #require(QuickSearch.score("net", in: "Network"))
        let word = try #require(QuickSearch.score("items", in: "Startup Items"))
        let inside = try #require(QuickSearch.score("work", in: "Network"))
        let scattered = try #require(QuickSearch.score("ntk", in: "Network"))
        #expect(exact > prefix && prefix > word && word > inside && inside > scattered)
    }

    @Test func ignoresCaseAndAccents() {
        #expect(QuickSearch.score("ubersicht", in: "Übersicht") == 1000)
        #expect(QuickSearch.score("xyz", in: "Übersicht") == nil)
    }

    @Test func keywordsFindPagesByTheirEnglishName() throws {
        let hit = try #require(QuickSearch.score("storage", title: "Speicherplatz", keywords: ["Storage"]))
        #expect(hit < 1000)
        #expect(QuickSearch.score("sg", title: "Netz", keywords: ["Storage"]) == nil)
    }
}
