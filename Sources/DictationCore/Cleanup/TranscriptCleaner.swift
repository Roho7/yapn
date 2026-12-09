/// A second pass over the formatted transcript for what rules cannot do: self-corrections
/// ("Monday, no wait, Tuesday"), hesitant restarts and garbled phrasing rewritten as the speaker meant it,
/// and lists spoken without markers.
public protocol TranscriptCleaner: Sendable {
    /// `instructions` is the style's system prompt, `cleanupPolicy(for:).instructions`.
    func clean(_ text: String, instructions: String) async throws -> String
    /// Gets ready for the next `clean` with these instructions. The on-device model's warm state fades after 5 to 10 s
    /// idle and takes ~700 ms to rebuild, so callers prewarm when a dictation starts, while the user is still speaking.
    func prewarm(instructions: String) async
}

extension TranscriptCleaner {
    public func prewarm(instructions: String) async {}
}

public enum CleanupOutcome: Sendable, Equatable {
    /// The style's gate let the text through without the cleaner: too short to be a sentence, or a command with nothing to drop.
    case skipped
    /// The cleaner's text, which passed `reviewCleanup`.
    case accepted(String)
    /// The cleaner's text (nil when it threw) and why the rule output is kept instead.
    case rejected(output: String?, CleanupRejection)
}

/// One cleanup pass over one formatted transcript.
public struct CleanupResult: Sendable, Equatable {
    /// The rule output the cleaner was given.
    public let input: String
    public let outcome: CleanupOutcome
    public let seconds: Double

    /// What to insert.
    public var text: String {
        if case .accepted(let output) = outcome { output } else { input }
    }

    public init(input: String, outcome: CleanupOutcome, seconds: Double) {
        self.input = input
        self.outcome = outcome
        self.seconds = seconds
    }
}

/// Runs `cleaner` on the rule output and keeps its answer only if the style's review accepts it.
/// Text the style's gate says needs nothing skips the cleaner, unless `always` is set.
/// It never throws: every failure falls back to `formatted`.
public func cleanup(_ formatted: String, with cleaner: any TranscriptCleaner, style: DictationStyle = .default, always: Bool = false) async -> CleanupResult {
    let policy = cleanupPolicy(for: style)
    guard always || policy.mayNeedCleanup(formatted) else { return CleanupResult(input: formatted, outcome: .skipped, seconds: 0) }
    let clock = ContinuousClock()
    let start = clock.now
    let outcome: CleanupOutcome
    do {
        let cleaned = policy.normalize(try await cleaner.clean(formatted, instructions: policy.instructions))
        outcome = policy.review(formatted, cleaned).map { .rejected(output: cleaned, $0) } ?? .accepted(cleaned)
    } catch {
        outcome = .rejected(output: nil, .failed("\(error)"))
    }
    let elapsed = start.duration(to: clock.now)
    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    return CleanupResult(input: formatted, outcome: outcome, seconds: seconds)
}
