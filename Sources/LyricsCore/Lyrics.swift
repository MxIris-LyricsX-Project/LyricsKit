import Foundation

public final class Lyrics: LosslessStringConvertible {
    public var lines: [LyricsLine] = []
    public var idTags: [IDTagKey: String] = [:]
    public var metadata: Metadata = .init()

    public init(lines: [LyricsLine], idTags: [IDTagKey: String], metadata: Metadata = Metadata()) {
        self.lines = lines
        self.idTags = idTags
        self.metadata = metadata
        for idx in self.lines.indices {
            self.lines[idx].lyrics = self
        }
        self.metadata.attachmentTags = Set(self.lines.flatMap(\.attachments.content.keys))
    }

    public convenience init?(_ description: String) {
        var idTags: [IDTagKey: String] = [:]
        LyricsPatternMatching.identifierTags(in: description).forEach { identifierTag in
            let key = identifierTag.key.trimmingCharacters(in: .whitespaces)
            let value = identifierTag.value.trimmingCharacters(in: .whitespaces)
            if !value.isEmpty {
                idTags[.init(key)] = value
            }
        }

        let lines = LyricsPatternMatching.lyricsLines(in: description).flatMap { lyricsLine -> [LyricsLine] in
            let positions = resolveTimeTag(String(lyricsLine.timeTags))

            var line = LyricsLine(content: String(lyricsLine.content), position: 0)

            if let translation = lyricsLine.translation, !translation.isEmpty {
                line.attachments[.translation()] = String(translation)
            }

            return positions.map { position in
                var positionedLine = line
                positionedLine.position = position
                return positionedLine
            }
        }.sorted {
            $0.position < $1.position
        }

        guard !lines.isEmpty else {
            return nil
        }
        self.init(lines: lines, idTags: idTags)

        LyricsPatternMatching.attachmentLines(in: description).forEach { attachmentLine in
            let positions = resolveTimeTag(String(attachmentLine.lastTimeTag))

            let attachmentTag = String(attachmentLine.tag)
            let attachment = String(attachmentLine.content)

            for position in positions {
                if case .found(at: let index) = lineIndex(of: position) {
                    self.lines[index].attachments[.init(attachmentTag)] = attachment
                    if let timing = self.lines[index].attachments.synchronizedTextTiming,
                       !timing.isValid(forCharacterCount: self.lines[index].content.count) {
                        self.lines[index].attachments.synchronizedTextTiming = nil
                    }
                }
            }
        }
        metadata.data[.attachmentTags] = Set(self.lines.flatMap(\.attachments.content.keys))
    }

    public var description: String {
        let components = idTags.map { "[\($0.key.rawValue):\($0.value)]" }
            + lines.map(\.description)
        return components.joined(separator: "\n")
    }

    public var legacyDescription: String {
        let components = idTags.map { "[\($0.key.rawValue):\($0.value)]" } + lines.map { "[\($0.timeTag)]\($0.content)" + ($0.attachments.translation().map { "【\($0)】" } ?? "") }
        return components.joined(separator: "\n")
    }

    public struct IDTagKey: RawRepresentable, Hashable {
        public var rawValue: String

        public init(_ rawValue: String) {
            self.rawValue = rawValue
        }

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let title = IDTagKey("ti")
        public static let album = IDTagKey("al")
        public static let artist = IDTagKey("ar")
        public static let author = IDTagKey("au")
        public static let lrcBy = IDTagKey("by")
        public static let offset = IDTagKey("offset")
        public static let length = IDTagKey("length")
    }

    public struct Metadata {
        public var data: [Key: Any]

        public init(data: [Key: Any] = [:]) {
            self.data = data
        }

        public struct Key: RawRepresentable, Hashable {
            public var rawValue: String

            public init(_ rawValue: String) {
                self.rawValue = rawValue
            }

            public init(rawValue: String) {
                self.rawValue = rawValue
            }
        }
    }
}

extension Lyrics {
    public var offset: Int {
        get {
            return idTags[.offset].flatMap { Int($0) } ?? 0
        }
        set {
            idTags[.offset] = "\(newValue)"
        }
    }

    public var timeDelay: TimeInterval {
        get {
            return TimeInterval(offset) / 1000
        }
        set {
            offset = Int(newValue * 1000)
        }
    }

    public var length: TimeInterval? {
        get {
            guard let lengthTag = idTags[.length],
                  let lengthComponents = LyricsPatternMatching.base60Time(in: lengthTag) else {
                return nil
            }
            let minutes = lengthComponents.minutes.flatMap { Double($0) } ?? 0
            let seconds = Double(lengthComponents.seconds) ?? 0
            return minutes * 60 + seconds
        }
        set {
            guard let newValue = newValue else {
                idTags.removeValue(forKey: .length)
                return
            }
            let fmt = NumberFormatter()
            fmt.minimumFractionDigits = 0
            fmt.maximumFractionDigits = 2
            let str = fmt.string(from: newValue as NSNumber)
            idTags[.length] = str
        }
    }

    fileprivate enum Match {
        case found(at: Int)
        case notFound(insertAt: Int)
    }

    fileprivate func lineIndex(of position: TimeInterval) -> Match {
        var left = 0
        var right = lines.count - 1

        while left <= right {
            let mid = (left + right) / 2
            let candidate = lines[mid]
            if candidate.position < position {
                left = mid + 1
            } else if position < candidate.position {
                right = mid - 1
            } else {
                return .found(at: mid)
            }
        }
        return .notFound(insertAt: left)
    }

    public subscript(_ position: TimeInterval) -> (currentLineIndex: Int?, nextLineIndex: Int?) {
        let index: Int
        switch lineIndex(of: position) {
        case .found(at: let i): index = i + 1
        case .notFound(insertAt: let i): index = i
        }
        let current = (0 ..< index).reversed().first { lines[$0].enabled }
        let next = lines[index...].firstIndex(where: \.enabled)
        return (current, next)
    }
}

extension Lyrics {
    public func filtrate(isIncluded predicate: NSPredicate) {
        for (index, lyric) in lines.enumerated() {
            if !predicate.evaluate(with: lyric) {
                lines[index].enabled = false
            }
        }
    }
}

// MARK: CustomStringConvertible

extension Lyrics.Metadata: CustomStringConvertible {
    public var description: String {
        return Mirror(reflecting: self).children.map { "[\($0!):\($1)]" }.joined(separator: "\n")
    }
}

extension Lyrics.IDTagKey: CustomStringConvertible {
    public var description: String {
        return rawValue
    }
}
