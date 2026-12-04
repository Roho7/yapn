import Foundation

/// A term the user wants written exactly one way, and the mishearings that should become it.
public struct PersonalWord: Sendable, Equatable {
    public let written: String
    public let heardAs: [String]

    public init(written: String, heardAs: [String] = []) {
        self.written = written
        self.heardAs = heardAs
    }
}

public enum PersonalWords {
    public static let defaultFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Yapn/words.txt")

    /// One term per line: `Written` or `Written: heard one, heard two`. Blank lines and `#` lines are skipped.
    /// A missing or unreadable file contributes nothing.
    public static func load(from file: URL = defaultFile) -> [PersonalWord] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return parse(text)
    }

    static func parse(_ text: String) -> [PersonalWord] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            guard let separator = line.range(of: ": ") else { return PersonalWord(written: line) }
            let written = line[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
            guard !written.isEmpty else { return nil }
            let heardAs = line[separator.upperBound...]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return PersonalWord(written: written, heardAs: heardAs)
        }
    }
}

/// Rewrites runs of plain words that spell a personal word. Runs after `resolveNames`, so "slash roho mode"
/// still resolves through the skill catalog first and its name is no longer a word run.
func applyPersonalWords(_ elements: [Element], context: FormattingContext) -> [Element] {
    guard !context.personalWords.isEmpty else { return elements }
    let resolver = NameResolver(pairs: context.personalWords.flatMap { word in
        ([word.written] + word.heardAs).map { (spoken: $0, written: word.written) }
    })
    var result: [Element] = []
    var i = 0
    while i < elements.count {
        var words: [Word] = []
        for element in elements[i...].prefix(maxNameWords) {
            guard case .word(let word) = element else { break }
            words.append(word)
            if !word.trailing.isEmpty { break }
        }
        if let hit = resolver.match(words) {
            result.append(.name(hit.name, trailing: words[hit.wordCount - 1].trailing))
            i += hit.wordCount
        } else {
            result.append(elements[i])
            i += 1
        }
    }
    return result
}
