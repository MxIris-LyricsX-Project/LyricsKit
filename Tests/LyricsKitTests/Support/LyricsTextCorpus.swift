import Foundation
@testable import LyricsCore

/// Lyrics text to run the patterns and the parser over.
enum LyricsTextCorpus {
    /// Hand-picked inputs at the edges of the patterns: every kind of line
    /// break, whitespace the two regex engines could classify differently,
    /// combining marks, emoji, non-ASCII decimal digits, the shapes each
    /// pattern almost matches, and Prepend characters (U+0600, U+06DD), which
    /// join the character after them into one grapheme cluster, so a match can
    /// only be found there by trying a start position inside a character.
    static let edgeCases: [String] = [
        "", "[00:01]", "[00:01.50]abc", "[00:01][00:02]abc【译】tail", "[00:01][tr]abc", "[00:01][00:02][tr]x",
        "[ti:Title]", "[ti: Title ]\r\n[ar:X]\r\n", "[00:01]a\r\n[00:02]b\r\n", "[00:01]a\r[00:02]b",
        "[00:01]a\u{2028}[00:02]b", "[00:01]a\u{85}b", "[00:01]a\u{0B}b", "[00:01]a\u{0C}b",
        "[ti:a\u{2028}b]", "[ti:a]\u{2028}", "[ti:a]\u{85}", "[ti:a]\u{0B}", "[ti:a]\u{0C}", "[ti:a]\r", "[ti:a]\r\n",
        "[00:01]e\u{301}【x\u{301}】", "[00:01]\u{301}", "[\u{301}0:01]", "[１:00]x", "[٣:00]x", "[𝟘:00]x",
        "3:25", " 3:25 ", "3:25\n", "3:25\r\n", "3:25\u{2028}", "3:25\u{85}", "\u{0B}3:25\u{0B}", "\u{85}3:25",
        "\u{A0}3:25\u{3000}", "1x5", "1é5", "1e\u{301}5", "1\u{301}5", "1\n5", "1\r5", "1\u{2028}5", "1👨‍👩‍👧5", "1😀5",
        "12:34.56", "12:34:56", ":5", "5:", "１:２", "\t3:25\t",
        "<0,0><100,1><200,2><300>", "<a,1,3><b,3,5>", "<a<b,1,3>", "<,1,2>", "<\n,1,2>", "<a\n,1,2>",
        "<😀,0,1>", "<e\u{301},0,1>",
        "[00:01.00][tt]<0,0><500,2><1000>", "[00:01][00:02][tr:zh-Hans]译文", "[00:01]\n[ti:x]",
        "[+1:00]a", "[-1:00]a", "[--1:00]a", "[00:01]a【b】c【d】e", "[00:01]a【b", "[00:01]a【b\n】", "[00:01]【】",
        "[00:01]a】b", "\n\n[00:01]a", "\r\n\r\n[00:01]a\r\n", "[ti:a:b:c]", "[ti:]", "[:x]", "[[ti:x]]", "[ti:x] ",
        "[00:01.]a", "[00:.5]a", "[0:1.5.5]a",
        "\u{600}[00:01]a", "\u{600}<0,0><500>", "\u{600}<a,1,2>", "x\u{6DD}[00:01]", "x\u{6DD}<100,1>",
        "[00:01]a\u{600}【b】", "[ti:\u{600}]", "\u{600}3:25", "3\u{600}:25", "<\u{600},0,1>",
        "[00:01]a\n\u{600}[00:02]b", "[00:01]a\n[00:01][tr]\u{600}x",
    ]

    /// Every fixture file's text, and every string inside the JSON fixtures,
    /// which is where the providers' LRC payloads are.
    static let fixtures: [String] = {
        guard let fixturesURL = Bundle.module.url(forResource: "Fixtures", withExtension: nil),
              let enumerator = FileManager.default.enumerator(at: fixturesURL, includingPropertiesForKeys: nil) else {
            return []
        }
        var texts: [String] = []
        for case let fileURL as URL in enumerator {
            guard let data = try? Data(contentsOf: fileURL), let text = String(data: data, encoding: .utf8) else {
                continue
            }
            texts.append(text)
            if fileURL.pathExtension == "json", let object = try? JSONSerialization.jsonObject(with: data) {
                collectStrings(in: object, into: &texts)
            }
        }
        return texts
    }()

    /// Strings stitched together from pieces of lyrics syntax and the
    /// characters the edge cases are about. The seed is fixed, so every run
    /// sees the same strings.
    static func randomStrings(count: Int, seed: UInt64) -> [String] {
        var generator = SeededRandomNumberGenerator(seed: seed)
        return (0 ..< count).map { _ in
            let tokenCount = Int.random(in: 0 ... 30, using: &generator)
            return (0 ..< tokenCount).map { _ in randomStringTokens.randomElement(using: &generator)! }.joined()
        }
    }

    /// Lyrics documents built line by line from lyrics syntax, with ASCII
    /// digits only (a non-ASCII digit in a time tag traps; see
    /// `containsTrappingTimeTag(_:)`) and few distinct time tags, so that
    /// attachment lines often land on a lyrics line.
    static func randomDocuments(count: Int, seed: UInt64) -> [String] {
        var generator = SeededRandomNumberGenerator(seed: seed)
        return (0 ..< count).map { _ in
            let lineCount = Int.random(in: 0 ... 12, using: &generator)
            var document = ""
            for _ in 0 ..< lineCount {
                let tokenCount = Int.random(in: 1 ... 8, using: &generator)
                for _ in 0 ..< tokenCount {
                    document += randomDocumentTokens.randomElement(using: &generator)!
                }
                document += lineSeparators.randomElement(using: &generator)!
            }
            return document
        }
    }

    /// The `.lrcx` files of a LyricsX lyrics library, `~/Music/LyricsX` unless
    /// `LYRICSKIT_LYRICS_LIBRARY_DIRECTORY` names another directory. A sample of
    /// 200 files spread over the library by default;
    /// `LYRICSKIT_LYRICS_LIBRARY_SWEEP_LIMIT` sets the count, `all` takes every file.
    static let lyricsLibrary: [String] = {
        let environment = ProcessInfo.processInfo.environment
        let directoryURL = environment["LYRICSKIT_LYRICS_LIBRARY_DIRECTORY"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/LyricsX")
        guard let fileURLs = try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) else {
            return []
        }
        let lyricsFileURLs = fileURLs
            .filter { $0.pathExtension == "lrcx" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let sweepLimit = environment["LYRICSKIT_LYRICS_LIBRARY_SWEEP_LIMIT"]
        let sampleSize = sweepLimit == "all" ? lyricsFileURLs.count : sweepLimit.flatMap(Int.init) ?? 200
        let sampledFileURLs: [URL]
        if sampleSize >= lyricsFileURLs.count {
            sampledFileURLs = lyricsFileURLs
        } else {
            let step = Double(lyricsFileURLs.count) / Double(max(sampleSize, 1))
            sampledFileURLs = (0 ..< sampleSize).map { lyricsFileURLs[Int(Double($0) * step)] }
        }
        return sampledFileURLs.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }()

    /// Whether parsing `text` would trap in `resolveTimeTag(_:)` (any engine):
    /// a time tag whose digits are not all ASCII.
    static func containsTrappingTimeTag(_ text: String) -> Bool {
        text.matches(of: timeTagRegex).contains { match in
            let (_, minutes, seconds) = match.output
            return !minutes.allSatisfy(\.isASCII) || !seconds.allSatisfy(\.isASCII)
        }
    }

    // MARK: - Building blocks

    private static let randomStringTokens: [String] = [
        "[", "]", ":", ".", "+", "-", ",", "<", ">", "0", "1", "2", "5", "9", "12", "00", "【", "】",
        "\n", "\r", "\r\n", "\u{2028}", "\u{2029}", "\u{85}", "\u{0B}", "\u{0C}", " ", "\t", "\u{A0}", "\u{3000}",
        "a", "x", "中", "ア", "e\u{301}", "\u{301}", "\u{600}", "\u{6DD}", "１", "٣", "𝟘", "👨‍👩‍👧", "😀", "ti", "ar", "offset",
        "[00:01.50]", "[01:02]", "[-1:00]", "[tr]", "[tt]", "<100,2>", "<500>", "<ab,1,3>", "[ti:", "【x】", "3:25",
    ]

    private static let randomDocumentTokens: [String] = [
        "[00:01]", "[00:01]", "[00:01.50]", "[01:02]", "[-1:00]", "[+0:03]", "[00:01][01:02]",
        "[ti:Title]", "[ar: Artist ]", "[length:3:25]", "[length: 125.5 ]", "[length:1x5]", "[offset:500]", "[ti:",
        "[tr]", "[tr:zh-Hans]", "[tt]", "[fu]", "[ro]", "<0,0>", "<500,2>", "<1000>", "<か,0,1>", "<a<b,1,3>", "<x,3,1>",
        "【", "】", "【译】", "]", "[", ":", ".", ",", " ", "\t", "a", "Hello", "中文", "ア", "e\u{301}", "😀", "1", "25",
    ]

    private static let lineSeparators: [String] = ["\n", "\n", "\n", "\r\n", "\r", "\u{2028}", "\u{85}"]

    private static func collectStrings(in object: Any, into texts: inout [String]) {
        switch object {
        case let string as String:
            texts.append(string)
        case let array as [Any]:
            for element in array {
                collectStrings(in: element, into: &texts)
            }
        case let dictionary as [String: Any]:
            for value in dictionary.values {
                collectStrings(in: value, into: &texts)
            }
        default:
            break
        }
    }
}
