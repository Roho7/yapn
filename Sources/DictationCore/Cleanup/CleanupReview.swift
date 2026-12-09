/// Why a cleaner's output was thrown away in favour of the rule output.
public enum CleanupRejection: Sendable, Equatable, CustomStringConvertible {
    /// The cleaner threw: the model was unavailable, refused, or hit a guardrail.
    case failed(String)
    case empty
    /// A code token the rules wrote is missing, and no correction cue could explain why.
    case droppedToken(String)
    /// The output holds a code token the input did not: a rule token rewritten, or one made up.
    case changedToken(String)
    /// A question became a statement.
    case droppedQuestionMark
    /// Content words the input did not have, more than a rephrasing needs: it answered, explained or made things up.
    case addedWords([String])
    /// Input words a command left out that are not connectives.
    case deletedWords([String])
    /// Too few of the input's content words survived: it summarised, or dropped what the speaker meant.
    case droppedMeaning(kept: Int, of: Int)
    /// A content word of the correction's replacement is missing: the cleaner kept the version the speaker retracted.
    case droppedReplacement(String)
    /// A negation appeared or went away: "don't ship it" became "ship it".
    case flippedNegation
    /// The output is mostly capitals where the input was not: the model shouted.
    case shouting
    /// A command came back on more than one line; pasted into a shell, a newline runs it.
    case multiline
    /// A command with an odd number of double quotes, which leaves the shell waiting for more.
    case unbalancedQuotes

    public var description: String {
        switch self {
        case .failed(let error): "cleaner failed: \(error)"
        case .empty: "cleaner returned nothing"
        case .droppedToken(let token): "dropped \(token)"
        case .changedToken(let token): "wrote \(token), which the input does not have"
        case .droppedQuestionMark: "dropped the question"
        case .addedWords(let words): "added words: \(words.joined(separator: " "))"
        case .deletedWords(let words): "deleted words the command needs: \(words.joined(separator: " "))"
        case .droppedMeaning(let kept, let total): "kept \(kept) of \(total) content words"
        case .droppedReplacement(let word): "dropped \(word) from the correction"
        case .flippedNegation: "added or dropped a negation"
        case .shouting: "wrote the text in capitals"
        case .multiline: "wrote more than one line"
        case .unbalancedQuotes: "left a double quote open"
        }
    }
}

/// Accepts a rewrite of dictated prose if it still says what the speaker said and nothing more.
/// The cleaner may reword, reorder and drop stumbles, so the review compares content words, not word order:
/// - every code token and number comes through exactly, unless a correction cue may have retracted it;
/// - a transcript holding a question still holds one, and without a correction cue a negation neither appears nor goes;
/// - at most one new content word, plus one per five the output has, may appear, so a reply or an explanation fails;
/// - one of the input's distinct content words per six it has may go, or half after a correction cue, so a summary fails
///   and a short sentence keeps every one ("she wants, she needs" may not become "she wants"). A word in a clause the
///   speaker abandoned is free ("try" in "we could try, we could use"), and a near spelling counts as the same word,
///   so a transcription slip may be fixed ("billin" is "billing");
/// - the replacement after the last correction cue survives whole, so the retracted version is the one that goes.
public func reviewCleanup(input: String, output: String) -> CleanupRejection? {
    if output.allSatisfy(\.isWhitespace) { return input.allSatisfy(\.isWhitespace) ? nil : .empty }

    if isShouting(output), !isShouting(input) { return .shouting }

    let inputTokens = Set(codeTokens(in: input)), outputTokens = codeTokens(in: output)
    if let changed = outputTokens.first(where: { !inputTokens.contains($0) }) { return .changedToken(changed) }
    let corrected = hasCorrectionCue(input)
    if !corrected, let dropped = codeTokens(in: input).first(where: { !outputTokens.contains($0) }) {
        return .droppedToken(dropped)
    }
    if input.contains("?"), !output.contains("?") { return .droppedQuestionMark }
    if !corrected, isNegated(input) != isNegated(output) { return .flippedNegation }

    let said = contentWords(input), written = contentWords(output)
    let added = written.filter { word in !said.contains { isSameWord($0, word) } }
    if added.count > 1 + written.count / 5 { return .addedWords(added) }
    let dropped = said.filter { word in !written.contains { isSameWord($0, word) } }
    let spoken = spokenWords(input)
    let lost = dropped.filter { !isAbandoned($0, in: spoken) }
    if lost.count > said.count / (corrected ? 2 : 6) { return .droppedMeaning(kept: said.count - dropped.count, of: said.count) }
    if let replacement = replacementAfterLastCue(input),
       let missing = contentWords(String(replacement)).first(where: { word in !written.contains { isSameWord($0, word) } }) {
        return .droppedReplacement(missing)
    }
    return nil
}

/// Mostly capitals, so a sentence in caps but not an acronym or two in a normal one.
private func isShouting(_ text: String) -> Bool {
    let letters = text.filter(\.isLetter)
    return letters.count >= 6 && letters.filter(\.isUppercase).count * 10 > letters.count * 7
}

/// Words that start a self-correction. "instead" is left out: "from AuthContext instead of props" is not one.
private var correctionCue: Regex<Substring> {
    /\b(?:actually|no,? wait|wait,? no|scratch|i mean|sorry|make that|or rather|correction)\b|\bno,/.ignoresCase()
}

func hasCorrectionCue(_ text: String) -> Bool {
    text.contains(correctionCue)
}

/// The text after the last cue, which is the speaker's final version. "scratch" names what goes, not what replaces it.
private func replacementAfterLastCue(_ text: String) -> Substring? {
    guard let cue = text.matches(of: correctionCue).last, !cue.output.lowercased().hasPrefix("scratch") else { return nil }
    return text[cue.range.upperBound...]
}

/// The same stem, or a spelling a letter or two off it that shares all but one of the shorter word's letters up front.
private func isSameWord(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    let prefix = zip(a, b).prefix { $0 == $1 }.count
    return prefix >= 4 && prefix >= min(a.count, b.count) - 1
}

/// The word sits in a clause the speaker broke off: the word before it, not an article, is said again within the next
/// three words, as "could" is in "we could try, we could use".
private func isAbandoned(_ word: String, in spoken: [String]) -> Bool {
    spoken.indices.contains { i in
        guard i > 0, stem(spoken[i]) == word, !determiners.contains(spoken[i - 1]) else { return false }
        return spoken[(i + 1)..<min(i + 4, spoken.count)].contains(spoken[i - 1])
    }
}

private let negations: Set<String> = [
    "not", "no", "never", "nothing", "nobody", "none", "nor", "without",
    "dont", "doesnt", "didnt", "cant", "cannot", "couldnt", "wont", "wouldnt", "shouldnt", "isnt", "arent", "wasnt",
    "werent", "havent", "hasnt", "hadnt", "mustnt", "neednt",
]

private func isNegated(_ text: String) -> Bool {
    spokenWords(text).contains(where: negations.contains)
}

/// The distinct words that carry what a text says, in order, roughly stemmed so "flickers" matches "flickering".
/// Function words, fillers, crutches and correction cues carry none, so rewording around them is free.
/// Negations are left to `isNegated`, so "do not" and "don't" are the same, and numbers to `codeTokens`, so "3,200" is "3200".
func contentWords(_ text: String) -> [String] {
    var seen = Set<String>()
    return spokenWords(text).filter { $0.count > 1 && $0.allSatisfy(\.isLetter) && !functionWords.contains($0) && !negations.contains($0) }.map(stem).filter { seen.insert($0).inserted }
}

private func stem(_ word: String) -> String {
    var stem = word
    if let suffix = ["ing", "ed", "es", "s"].first(where: { stem.count > $0.count + 2 && stem.hasSuffix($0) }) {
        stem.removeLast(suffix.count)
    }
    if stem.count > 3, stem.hasSuffix("e") { stem.removeLast() }
    return stem
}

/// `spokenWords` drops apostrophes, so "it's" is "its" and "I'll" is "ill".
private let functionWords: Set<String> = [
    "a", "an", "the", "this", "that", "these", "those", "there", "here", "it", "its", "itself",
    "i", "im", "ive", "id", "ill", "me", "my", "mine", "we", "were", "weve", "wed", "us", "our", "ours",
    "you", "youre", "youve", "youd", "youll", "your", "yours", "he", "hes", "him", "his", "she", "shes", "her",
    "they", "theyre", "theyve", "theyd", "theyll", "them", "their", "thats", "theres", "whats", "lets",
    "is", "am", "are", "was", "be", "been", "being", "do", "does", "did", "done", "doing",
    "have", "has", "had", "having", "will", "would", "shall", "should", "can", "could", "may", "might", "must",
    "go", "goes", "going", "gonna", "wanna", "gotta", "get", "gets", "got", "make", "makes",
    "and", "or", "but", "so", "then", "if", "because", "as", "than", "also", "too", "plus", "though", "while",
    "of", "to", "in", "on", "at", "by", "for", "with", "from", "into", "onto", "about", "up", "down", "out", "over",
    "what", "which", "who", "whom", "whose", "when", "where", "why", "how", "whether",
    "some", "any", "all", "each", "every", "both", "either", "neither", "much", "many", "more", "most", "such",
    "very", "really", "just", "only", "even", "still", "already", "yet", "now", "please",
    "yes", "yeah", "yep", "okay", "ok", "oh", "well",
    "um", "umm", "uh", "er", "erm", "ah", "hmm", "mm",
    "like", "basically", "literally", "actually", "honestly", "totally", "kind", "sort", "know", "mean", "thing", "stuff",
    "sorry", "wait", "scratch", "instead", "rather",
]

/// Tokens a cleaner must copy exactly: backticked spans, words holding a code symbol
/// (`/grill-me`, `--dry-run`, `-c`, `src/lib/`, `auth.ts`, `max_retry`, `useAuth`), and numbers (`3200`, `14th`).
/// Sentence punctuation around a word is not part of it, so "auth.ts." gives `auth.ts`, and "3,200" is `3200`.
func codeTokens(in text: String) -> [String] {
    let backticked = /`[^`]+`/
    let spans = text.matches(of: backticked).map { String($0.output) }
    let words = text.replacing(backticked, with: " ")
        .split(whereSeparator: \.isWhitespace)
        .map { String($0.drop { "(\"'".contains($0) }.reversed().drop { ",.;:!?)\"'".contains($0) }.reversed()) }
        .map { $0.wholeMatch(of: /\d{1,3}(?:,\d{3})+/) == nil ? $0 : $0.filter { $0 != "," } }
        .filter(isCodeToken)
    return spans + words
}

private func isCodeToken(_ word: String) -> Bool {
    guard word.contains(where: { $0.isLetter || $0.isNumber }) else { return false }
    return word.contains("/") || word.contains("_") || word.contains(where: \.isNumber)
        || word.wholeMatch(of: /-+[A-Za-z].*/) != nil
        || word.contains(/[A-Za-z0-9]\.[A-Za-z]/)
        || word.contains(/[a-z][A-Z]/)
}
