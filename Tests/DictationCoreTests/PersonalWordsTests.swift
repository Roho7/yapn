import Foundation
import Testing
@testable import DictationCore

private func context(_ words: [PersonalWord], skills: [String] = []) -> FormattingContext {
    FormattingContext(skills: skills, personalWords: words)
}

struct PersonalWordFormattingTests {
    @Test func heardAsAliasBecomesTheWrittenForm() {
        let ctx = context([PersonalWord(written: "Supabase", heardAs: ["superbase"])])
        #expect(format("Store it in Superbase.", context: ctx) == "Store it in Supabase.")
    }

    @Test func writtenFormMatchesSpokenWordsWithoutAnAlias() {
        let ctx = context([PersonalWord(written: "/roho-mode")])
        #expect(format("run roho mode now", context: ctx) == "run /roho-mode now")
    }

    @Test func mishearingOfASlashTermIsFixedByAlias() {
        let ctx = context([PersonalWord(written: "/roho-mode", heardAs: ["raho mode", "rojo mode"])])
        #expect(format("run Raho mode now", context: ctx) == "run /roho-mode now")
        #expect(format("run rojo mode now", context: ctx) == "run /roho-mode now")
    }

    @Test func longestMatchWins() {
        let ctx = context([PersonalWord(written: "Grok"), PersonalWord(written: "Grok bot")])
        #expect(format("ping the grok bot", context: ctx) == "ping the Grok bot")
        #expect(format("ask grok about it", context: ctx) == "ask Grok about it")
    }

    @Test func trailingPunctuationIsKept() {
        let ctx = context([PersonalWord(written: "Yapn", heardAs: ["yap and"])])
        #expect(format("I love Yap and, really.", context: ctx) == "I love Yapn, really.")
        #expect(format("I love yapn.", context: ctx) == "I love Yapn.")
    }

    @Test func matchStopsAtPunctuation() {
        let ctx = context([PersonalWord(written: "Grok bot")])
        #expect(format("grok, bot", context: ctx) == "grok, bot")
    }

    @Test func wordsNotInTheListAreUntouched() {
        let ctx = context([PersonalWord(written: "Supabase", heardAs: ["superbase"])])
        #expect(format("Store it in the database.", context: ctx) == "Store it in the database.")
    }

    @Test func slashSkillStillResolvesOnce() {
        let ctx = context([PersonalWord(written: "/roho-mode")], skills: ["roho-mode"])
        #expect(format("run slash roho mode now", context: ctx) == "run /roho-mode now")
    }

    @Test func listIsIgnoredForShellStyle() {
        let ctx = context([PersonalWord(written: "Supabase", heardAs: ["superbase"])])
        #expect(format("superbase", context: ctx, style: .shell) == format("superbase", context: none, style: .shell))
    }
}

private let none = FormattingContext()

struct PersonalWordsFileTests {
    private func load(_ text: String) throws -> [PersonalWord] {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("words-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(text.utf8).write(to: file)
        return PersonalWords.load(from: file)
    }

    @Test func parsesWrittenFormsAndAliases() throws {
        let words = try load("Yapn\nSupabase: superbase, super base\n")
        #expect(words == [
            PersonalWord(written: "Yapn", heardAs: []),
            PersonalWord(written: "Supabase", heardAs: ["superbase", "super base"]),
        ])
    }

    @Test func skipsCommentsAndBlankLines() throws {
        let words = try load("# my words\n\nGrok\n   \n  # indented comment\nVM\n")
        #expect(words.map(\.written) == ["Grok", "VM"])
    }

    @Test func splitsOnlyOnTheFirstColonSpace() throws {
        let words = try load("/roho-mode: raho mode: rojo mode\n")
        #expect(words == [PersonalWord(written: "/roho-mode", heardAs: ["raho mode: rojo mode"])])
    }

    @Test func missingFileGivesNoWords() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-words-\(UUID().uuidString).txt")
        #expect(PersonalWords.load(from: file) == [])
    }
}
