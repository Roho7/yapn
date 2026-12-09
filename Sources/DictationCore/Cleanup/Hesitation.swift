/// Words a speaker leans on while thinking. Each counts only where it cannot be doing grammatical work:
/// "like" after "I" or "looks" is a verb or a comparison, "kind of" after "what" or "a" names a kind,
/// and "you know" after "do" asks a question.
struct Crutch {
    let words: [String]
    var notAfter: Set<String> = []
}

let determiners: Set<String> = [
    "a", "an", "the", "this", "that", "these", "those", "what", "which", "some", "any", "every", "each",
    "same", "one", "no", "my", "your", "our", "their", "his", "her", "all", "other", "another", "different",
]

/// `spokenWords` drops apostrophes, so "don't" is "dont" and "I'd" is "id".
let crutches: [Crutch] = [
    Crutch(words: ["you", "know"], notAfter: ["do", "did", "dont", "didnt", "if", "would", "will", "should", "let", "you"]),
    Crutch(words: ["i", "mean"], notAfter: ["what", "if", "thats"]),
    Crutch(words: ["kind", "of"], notAfter: determiners),
    Crutch(words: ["sort", "of"], notAfter: determiners),
    Crutch(words: ["basically"]),
    Crutch(words: ["literally"]),
    Crutch(words: ["like"], notAfter: [
        "i", "you", "we", "they", "he", "she", "id", "youd", "wed", "theyd", "would", "dont", "didnt", "doesnt", "not",
        "look", "looks", "looked", "seem", "seems", "seemed", "sound", "sounds", "feel", "feels", "felt",
        "something", "anything", "nothing", "just", "more", "what",
    ]),
]
