import Foundation

/// The language Ingress shows, set by the player: the game has its own
/// language setting, independent of the iPhone's.
public enum GameLanguage: String, CaseIterable, Codable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"

    /// Checked against a recording of the game in this language. The others
    /// come from a community translation sheet alone and may need corrections.
    public var isRecorded: Bool { self == .english || self == .simplifiedChinese || self == .japanese }

    /// Vision's languages, the game's own first. English follows because
    /// both games leave some text in English.
    public var recognitionLanguages: [String] {
        switch self {
        case .english: return ["en-US"]
        case .simplifiedChinese: return ["zh-Hans", "en-US"]
        case .traditionalChinese: return ["zh-Hant", "en-US"]
        case .japanese: return ["ja-JP", "en-US"]
        case .korean: return ["ko-KR", "en-US"]
        }
    }

    /// The language's own name, as a language menu shows it.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁體中文"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        }
    }

    /// Vision's fast recognition reads Latin script only.
    public var needsAccurateRecognition: Bool { self != .english }

    /// The lowest recognition confidence each kind of text needs. Vision
    /// reports Chinese, Japanese and Korean text at coarse levels, 0.3, 0.5
    /// or 1, even when every character is right, so their floors sit on those
    /// levels. Exact phrases, and two agreeing reads of item rows, remain the
    /// guard against misreads.
    public struct Confidence: Sendable, Equatable {
        /// An item row, a result label or percentage.
        public let line: Double
        /// A panel title.
        public let title: Double
        /// A notice box, and the drone footer.
        public let notice: Double
        /// One read of a notice clear enough to stand alone.
        public let clearNotice: Double
        public let header: Double
    }

    public var confidence: Confidence {
        self == .english
            ? Confidence(line: 0.5, title: 0.7, notice: 0.8, clearNotice: 0.95, header: 0.35)
            : Confidence(line: 0.3, title: 0.5, notice: 0.5, clearNotice: 0.5, header: 0.3)
    }
}

/// Every game phrase the recognizers match, for one game language, from a
/// community translation sheet and recordings.
/// Matching is exact after `GameText.normalized`: case, spaces and
/// punctuation don't count, and nothing is matched loosely.
public struct GameText: Sendable {
    public let language: GameLanguage
    private let packs: [Pack]

    public init(_ language: GameLanguage = .english) {
        self.language = language
        // The game's own text first; English remains, as both games keep some.
        packs = language == .english ? [.english] : [Pack.of(language), .english]
    }

    /// Lowercased letters and digits only. Kana, kanji and hanzi are letters,
    /// as is the long-vowel mark "ー".
    public static func normalized(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    // MARK: - Headers, notices, result labels

    public var headerPhrases: [HeaderPhraseMatcher.Phrase] { packs.flatMap(\.headers) }

    /// The notice and the language it was read in.
    public func notice(_ text: String) -> (notice: CommandNoticeReading.Notice, language: String)? {
        let key = Self.normalized(text)
        for pack in packs { if let notice = pack.notices[key] { return (notice, pack.code) } }
        return nil
    }

    public func isDroneFooter(_ text: String) -> Bool {
        let key = Self.normalized(text)
        return packs.contains { $0.droneFooter == key }
    }

    public func isHackingLabel(_ text: String) -> Bool {
        let key = Self.normalized(text)
        return packs.contains { $0.hackingLabel == key }
    }

    /// The language whose own Hacking Bonus label this is.
    public func hackingLabelLanguage(_ text: String) -> GameLanguage? {
        let key = Self.normalized(text)
        return packs.first { $0.hackingLabel == key }.flatMap { GameLanguage(rawValue: $0.code) }
    }

    /// The language whose own Bonus title this is.
    public func bonusTitleLanguage(_ text: String) -> GameLanguage? {
        let key = Self.normalized(text)
        return packs.first { $0.bonusTitle == key }.flatMap { GameLanguage(rawValue: $0.code) }
    }

    public func isSpeedLabel(_ text: String) -> Bool {
        let key = Self.normalized(text)
        return packs.contains { $0.speedLabel == key }
    }

    // MARK: - Gear panels

    public enum Title: Equatable, Sendable { case bonus, bounty, unsupported, message, other }

    /// A panel title. Another game language's Bonus title is `unsupported`,
    /// not a portal name; a cooldown or scanner message is `message`.
    public func title(_ text: String) -> Title {
        let key = Self.normalized(text)
        if packs.contains(where: { $0.bonusTitle == key }) { return .bonus }
        if packs.contains(where: { $0.bountyTitle == key }) || Self.otherBountyTitles.contains(key) { return .bounty }
        if Self.otherBonusTitles.contains(key) { return .unsupported }
        if packs.contains(where: { pack in pack.messageFragments.contains(where: key.contains) }) { return .message }
        return .other
    }

    /// Bonus titles of game languages without a pack yet.
    private static let otherBonusTitles: Set<String> = Set(
        GameLanguage.allCases.map { normalized(Pack.of($0).bonusTitle) })

    /// Every language's Bounty Claimed title, normalized.
    private static let otherBountyTitles: Set<String> = Set(
        GameLanguage.allCases.map { normalized(Pack.of($0).bountyTitle) })

    /// The effect a line says was applied, such as "ITO EN (+)". The sign
    /// must be read: an effect line without one is not an effect.
    public func effect(_ text: String) -> String? {
        var value = Self.compactTransmuter(text)
        while let last = value.last, last == "." || last == "。" { value.removeLast() }
        // "…applied" in most languages; "已使用…" leads in Traditional Chinese.
        if let suffix = packs.lazy.flatMap(\.effectSuffixes).first(where: value.hasSuffix) {
            value = String(value.dropLast(suffix.count))
        } else if let prefix = packs.lazy.flatMap(\.effectPrefixes).first(where: value.hasPrefix) {
            value = String(value.dropFirst(prefix.count))
        } else { return nil }
        switch value {
        case "itoen(+)", "itoentransmuter(+)": return "ITO EN (+)"
        case "itoen(-)", "itoentransmuter(-)": return "ITO EN (-)"
        default: return nil
        }
    }

    /// Whether a whole line is a countdown label of the game's map, such as
    /// "6d 12h", "12h 30m" or "45m": one or two groups of one to three
    /// digits, each followed by d, h, m or s, with optional spaces between.
    /// A round map button with a countdown shows through the translucent
    /// drop panel, and Vision reads it in whichever cell it falls (a Bonus
    /// panel of a tester report). The same in every language.
    public func isCountdown(_ text: String) -> Bool {
        let scalars = Array(text.trimmingCharacters(in: .whitespaces).unicodeScalars)
        var index = 0, groups = 0
        while index < scalars.count {
            guard groups < 2 else { return false }
            while groups > 0, index < scalars.count, scalars[index] == " " { index += 1 }
            let start = index
            while index < scalars.count, ("0"..."9").contains(scalars[index]) { index += 1 }
            guard (1...3).contains(index - start), index < scalars.count,
                  "dhms".unicodeScalars.contains(scalars[index]) else { return false }
            index += 1
            groups += 1
        }
        return groups > 0
    }

    // MARK: - Countdowns the game states

    /// The seconds a portal's cooldown message states, such as "Portal
    /// running hot. Cooldown in 118s", and the code of the pack whose
    /// template it matches. The message is the pack's template with its
    /// number put in, compared as other game text is (case, spaces and
    /// punctuation don't count): whatever follows `{0}` in the template,
    /// the unit first, must follow the number, so "1185", a misread of
    /// "118s", is no message. One to three digits without a leading zero:
    /// 1 to 999. Templates are data (`Pack.cooldownTemplate`); another
    /// language needs only its template.
    public func cooldown(_ text: String) -> (seconds: Int, language: String)? {
        let key = Self.normalized(text)
        for pack in packs {
            guard let parts = Self.templateParts(pack.cooldownTemplate),
                  let seconds = Self.statedNumber(in: key, prefix: parts.prefix, suffix: parts.suffix) else { continue }
            return (seconds, pack.code)
        }
        return nil
    }

    /// The drone view's move timer above MOVE, "59:58" or "0:42": one or
    /// two digits of minutes, a colon, two of seconds, as the game shows it
    /// in every language, with nothing else on the line but stray ASCII
    /// marks at its ends (Vision read "59:39*" and "59:37'" beside the map's
    /// markers). Seconds, 1 to 3,600: "0:00" (the drone may move) and
    /// anything above 60:00 give nothing.
    public func droneTimerSeconds(_ text: String) -> Int? { Self.droneTimerSeconds(text) }

    public static func droneTimerSeconds(_ text: String) -> Int? {
        // Each end loses ASCII marks and the whitespace beside them.
        let dropped = { (scalar: Unicode.Scalar) in isStrayMark(scalar) || CharacterSet.whitespaces.contains(scalar) }
        var scalars = Array(text.unicodeScalars)
        while let first = scalars.first, dropped(first) { scalars.removeFirst() }
        while let last = scalars.last, dropped(last) { scalars.removeLast() }
        guard let colon = scalars.firstIndex(of: ":"), (1...2).contains(colon), scalars.count == colon + 3,
              let minutes = asciiNumber(scalars[..<colon]), let seconds = asciiNumber(scalars[(colon + 1)...]),
              seconds < 60 else { return nil }
        let total = minutes * 60 + seconds
        return (1...3600).contains(total) ? total : nil
    }

    /// The seconds until a burned-out portal resets, from the game's burnout
    /// message, such as "Portal burned out. The Portal will reset in
    /// 03:29:05.", and the code of the pack whose template it matches. The
    /// game states hours, minutes and seconds: `能量塔过热故障。该能量塔将在` over
    /// `03:29:05 后重置。` on a Simplified Chinese recording. So the time must
    /// be one: one or two digits, a colon, two digits, a colon, two digits,
    /// ASCII or full-width, under 24 hours and not zero. The text before and
    /// after it, compared as other game text is, must be the template's. The
    /// colons keep a misread from passing for a time, so the English
    /// template, which ends with the time, needs no unit after it.
    public func burnout(_ text: String) -> (seconds: Int, language: String)? {
        let scalars = Array(text.unicodeScalars)
        for clock in Self.clocks(in: scalars) {
            let before = Self.normalized(String(String.UnicodeScalarView(scalars[..<clock.start])))
            let after = Self.normalized(String(String.UnicodeScalarView(scalars[clock.end...])))
            for pack in packs {
                guard let parts = Self.clockTemplateParts(pack.burnoutTemplate),
                      before == parts.prefix, after == parts.suffix else { continue }
                return (clock.seconds, pack.code)
            }
        }
        return nil
    }

    /// The seconds of each clock in `text` that `burnout(_:)` would take as
    /// the time, left to right, whatever the text around it.
    public static func clockSeconds(in text: String) -> [Int] {
        clocks(in: Array(text.unicodeScalars)).map(\.seconds)
    }

    /// Each time of day form "3:29:05" or "03:29:05" in `scalars`, left to
    /// right and apart: where it starts, where it ends (one past its last
    /// scalar) and its seconds.
    static func clocks(in scalars: [Unicode.Scalar]) -> [(start: Int, end: Int, seconds: Int)] {
        var found: [(start: Int, end: Int, seconds: Int)] = []
        var index = 0
        while index < scalars.count {
            if let clock = clock(in: scalars, at: index) {
                found.append(clock)
                index = clock.end
            } else {
                index += 1
            }
        }
        return found
    }

    private static func clock(in scalars: [Unicode.Scalar], at start: Int) -> (start: Int, end: Int, seconds: Int)? {
        var index = start, hours = 0
        while index < scalars.count, index - start < 2, let digit = scalarDigitValue(scalars[index]) {
            hours = hours * 10 + digit
            index += 1
        }
        guard index > start else { return nil }
        var parts = [hours]
        for _ in 0..<2 {
            guard index + 2 < scalars.count, isClockColon(scalars[index]),
                  let tens = scalarDigitValue(scalars[index + 1]), let ones = scalarDigitValue(scalars[index + 2]) else { return nil }
            parts.append(tens * 10 + ones)
            index += 3
        }
        guard parts[0] < 24, parts[1] < 60, parts[2] < 60 else { return nil }
        let seconds = parts[0] * 3600 + parts[1] * 60 + parts[2]
        return seconds > 0 ? (start, index, seconds) : nil
    }

    private static func isClockColon(_ scalar: Unicode.Scalar) -> Bool {
        scalar == ":" || scalar == "\u{FF1A}"
    }

    /// A template's text before and after `{0}`, normalized, for a time put
    /// in: nil without `{0}` or with nothing before it. The time's colons
    /// mark where it ends, so nothing need follow it.
    static func clockTemplateParts(_ template: String) -> (prefix: String, suffix: String)? {
        guard let range = template.range(of: "{0}") else { return nil }
        let prefix = normalized(String(template[..<range.lowerBound]))
        guard !prefix.isEmpty else { return nil }
        return (prefix, normalized(String(template[range.upperBound...])))
    }

    /// ASCII punctuation and symbols other than the colon.
    private static func isStrayMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x21...0x2F, 0x3B...0x40, 0x5B...0x60, 0x7B...0x7E: return true
        default: return false
        }
    }

    private static func asciiNumber(_ scalars: ArraySlice<Unicode.Scalar>) -> Int? {
        var value = 0
        for scalar in scalars {
            guard ("0"..."9").contains(scalar) else { return nil }
            value = value * 10 + Int(scalar.value - 48)
        }
        return value
    }

    /// A template's text before and after `{0}`, normalized. Nil without
    /// `{0}` or with nothing after it: the unit must follow the number.
    static func templateParts(_ template: String) -> (prefix: String, suffix: String)? {
        guard let range = template.range(of: "{0}") else { return nil }
        let suffix = normalized(String(template[range.upperBound...]))
        guard !suffix.isEmpty else { return nil }
        return (normalized(String(template[..<range.lowerBound])), suffix)
    }

    /// The number between `prefix` and `suffix` when `key` is exactly the
    /// two around one to three digits (ASCII or full-width) without a
    /// leading zero.
    static func statedNumber(in key: String, prefix: String, suffix: String) -> Int? {
        guard key.count > prefix.count + suffix.count, key.hasPrefix(prefix), key.hasSuffix(suffix) else { return nil }
        let digits = key.dropFirst(prefix.count).dropLast(suffix.count)
        guard (1...3).contains(digits.count), let first = digits.first, digitValue(first) != 0 else { return nil }
        var value = 0
        for character in digits {
            guard let digit = digitValue(character) else { return nil }
            value = value * 10 + digit
        }
        return value
    }

    /// 0 to 9 for one ASCII or full-width digit, else nil.
    public static func digitValue(_ character: Character) -> Int? {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return nil }
        return scalarDigitValue(scalar)
    }

    static func scalarDigitValue(_ scalar: Unicode.Scalar) -> Int? {
        switch scalar.value {
        case 0x30...0x39: return Int(scalar.value - 0x30)
        case 0xFF10...0xFF19: return Int(scalar.value - 0xFF10)
        default: return nil
        }
    }

    /// The English item a panel row names. A name ending in "…" or "...", or
    /// `clipped` at its column's edge, is its start: it counts only if that
    /// start begins exactly one item's name and is long enough to tell.
    public func item(named name: String, clipped: Bool = false) -> String? {
        if let transmuter = Self.transmuter(name) { return transmuter }
        var shown = name.trimmingCharacters(in: .whitespaces)
        let ellipsis = shown.hasSuffix("…") || shown.hasSuffix("...")
        if shown.hasSuffix("…") { shown.removeLast() } else if shown.hasSuffix("...") { shown.removeLast(3) }
        // A mark left inside is garbled text, not a shortened name.
        guard !shown.contains("…"), !shown.contains(".") else { return nil }
        let key = Self.normalized(shown)
        guard !key.isEmpty else { return nil }
        if !ellipsis, let item = packs.lazy.compactMap({ $0.items[key] }).first { return item }
        // Japanese panels drop a name's last word when it doesn't fit:
        // "Aegis" for Aegis シールド. Whole opening words must name one item.
        // Only a row that stops short of its column's edge: at the edge the
        // cut may fall inside a word, as it would in ポータルキー.
        if !ellipsis, !clipped, language != .english {
            let items = Set(packs.flatMap { $0.leadingWords[key] ?? [] })
            // A one-word name can't lose a word, so ポータル is the shield,
            // never ポータルキー.
            if items.count == 1, let item = items.first { return item }
        }
        guard ellipsis || clipped else { return nil }
        // Both transmuters share every start without their sign, so their
        // names are never candidates here.
        let candidates = Set(packs.flatMap { pack in
            pack.items.filter { name, _ in name.hasPrefix(key) && name.count > key.count }.map { ($0.value) }
        })
        guard candidates.count == 1, let item = candidates.first,
              let full = packs.lazy.compactMap({ pack in
                  pack.items.first { $0.value == item && $0.key.hasPrefix(key) }?.key }).first,
              key.count >= 3, Double(key.count) >= Double(full.count) * 0.5 else { return nil }
        return item
    }

    public static let levelledItems: Set<String> = ["Resonator", "XMP Burster", "Power Cube", "Ultra Strike"]
    public static let unlevelledItems: Set<String> = ["Portal Key", "Portal Shield", "Turret", "Link Amp",
        "Multi-Hack", "JARVIS Virus", "Heat Sink", "Kinetic Capsule", "Hypercube", "Force Amp",
        "ADA Refactor", "Aegis Shield", "SoftBank Ultra Link", "Capsule", "Media",
        "ITO EN Transmuter (+)", "ITO EN Transmuter (-)"]

    /// Transmuters are named alike in every language; only the sign tells
    /// them apart, so it is compared with the name, not stripped. A drop row
    /// shows the short name, "ITO EN (-)", as the effect line does.
    private static func transmuter(_ name: String) -> String? {
        switch compactTransmuter(name) {
        case "itoentransmuter(+)", "itoen(+)": return "ITO EN Transmuter (+)"
        case "itoentransmuter(-)", "itoen(-)": return "ITO EN Transmuter (-)"
        default: return nil
        }
    }

    static func compactTransmuter(_ text: String) -> String {
        String(text.lowercased().filter { !$0.isWhitespace }.map { character -> Character in
            switch character {
            // Minus signs and the dashes OCR reads one as.
            case "−", "－", "–", "—", "‐": return "-"
            case "＋": return "+"
            case "（": return "("
            case "）": return ")"
            default: return character
            }
        })
    }

    // MARK: - Export for the C++ logic layer

    /// One language pack's text, as the C++ parsers receive it at creation
    /// through the C ABI. The strings are already normalized
    /// where the pack stores them normalized, so a C++ matcher normalizes
    /// only the text it reads. `GameText` stays the one source of this data.
    public struct Table: Sendable, Equatable {
        public let code: String
        public let headers: [HeaderPhraseMatcher.Phrase]
        public let notices: [String: CommandNoticeReading.Notice]
        public let droneFooter: String
        public let hackingLabel: String
        public let speedLabel: String
        public let bonusTitle: String
        public let bountyTitle: String
        public let messageFragments: [String]
        public let effectSuffixes: [String]
        public let effectPrefixes: [String]
        public let items: [String: String]
        public let leadingWords: [String: Set<String>]
        /// The cooldown message's template around its number, normalized:
        /// empty strings for a pack without a usable template.
        public let cooldownPrefix: String
        public let cooldownSuffix: String
        /// The burnout message's template around its time, normalized: an
        /// empty prefix for a pack without one. The suffix may be empty, as
        /// in English, where the time ends the message.
        public let burnoutPrefix: String
        public let burnoutSuffix: String
    }

    /// The packs this text matches against, the game's own language first.
    public var tables: [Table] {
        packs.map { pack in
            Table(code: pack.code, headers: pack.headers, notices: pack.notices, droneFooter: pack.droneFooter,
                  hackingLabel: pack.hackingLabel, speedLabel: pack.speedLabel, bonusTitle: pack.bonusTitle,
                  bountyTitle: pack.bountyTitle, messageFragments: pack.messageFragments,
                  effectSuffixes: pack.effectSuffixes, effectPrefixes: pack.effectPrefixes, items: pack.items,
                  leadingWords: pack.leadingWords,
                  cooldownPrefix: Self.templateParts(pack.cooldownTemplate)?.prefix ?? "",
                  cooldownSuffix: Self.templateParts(pack.cooldownTemplate)?.suffix ?? "",
                  burnoutPrefix: Self.clockTemplateParts(pack.burnoutTemplate)?.prefix ?? "",
                  burnoutSuffix: Self.clockTemplateParts(pack.burnoutTemplate)?.suffix ?? "")
        }
    }

    /// Every language's Bonus title, normalized: `title(_:)`'s `unsupported`.
    public static var allBonusTitles: Set<String> { otherBonusTitles }

    /// Every language's Bounty Claimed title, normalized.
    public static var allBountyTitles: Set<String> { otherBountyTitles }

    // MARK: - Packs

    private struct Pack: Sendable {
        let code: String
        let headers: [HeaderPhraseMatcher.Phrase]
        /// Normalized notice text.
        let notices: [String: CommandNoticeReading.Notice]
        let droneFooter: String
        let hackingLabel: String
        let speedLabel: String
        let bonusTitle: String
        let bountyTitle: String
        /// Parts of the messages shown in a panel instead of drops.
        let messageFragments: [String]
        /// The portal cooldown message as the game's text sheet gives it,
        /// with `{0}` for the number (Docs/GAME_TEXT_TRANSLATIONS_ALL.csv).
        var cooldownTemplate = ""
        /// The burnout message, the game's own text, with `{0}` for the time
        /// until the portal resets. Empty for a language with no evidence
        /// of how the game fills `{0}` (`Docs/HACK_COUNTDOWNS.md`).
        var burnoutTemplate = ""
        /// Normalized, after the effect's name: "applied", "已应用".
        let effectSuffixes: [String]
        /// Before the effect's name, where the language puts it first.
        var effectPrefixes: [String] = []
        /// Normalized shown name to English item; transmuters are separate.
        let items: [String: String]
        /// A multi-word name's opening words, normalized, to its item.
        var leadingWords: [String: Set<String>] = [:]

        static func of(_ language: GameLanguage) -> Pack {
            switch language {
            case .english: return .english
            case .simplifiedChinese: return .simplifiedChinese
            case .traditionalChinese: return .traditionalChinese
            case .japanese: return .japanese
            case .korean: return .korean
            }
        }

        static func table(_ names: [(String, String)]) -> [String: String] {
            Dictionary(names.map { (GameText.normalized($0.0), $0.1) }, uniquingKeysWith: { first, _ in first })
        }

        /// The opening words of each multi-word name: "ポータル" for
        /// ポータル シールド. A single-word name has none.
        static func leading(_ names: [(String, String)]) -> [String: Set<String>] {
            var result: [String: Set<String>] = [:]
            for (shown, item) in names {
                let words = shown.split(whereSeparator: \.isWhitespace).map(String.init)
                guard words.count > 1 else { continue }
                for count in 1..<words.count {
                    result[GameText.normalized(words.prefix(count).joined()), default: []].insert(item)
                }
            }
            return result
        }

        static let english = Pack(
            code: "en",
            headers: [
                .init(phase: .command, words: ["command", "channel", "open"]),
                .init(phase: .presenting, words: ["incoming", "glyph", "sequence"]),
                .init(phase: .completed, words: ["glyph", "hack", "complete"]),
                // "GO!" is two characters. Anything less strict than a whole-header
                // match would classify stray map text as the input phase.
                .init(phase: .input, words: ["go"], requiresExactMatch: true),
            ],
            notices: ["simplehack": .simple, "complexhack": .complex, "requestkey": .requestKey,
                      "nokey": .noKey, "onlykey": .keysOnly, "invalidcommand": .invalid],
            droneFooter: "dronefootage", hackingLabel: "hackingbonus", speedLabel: "speedbonus",
            bonusTitle: "bonusitems", bountyTitle: "bountyclaimed",
            messageFragments: ["bonus", "bounty", "claimed", "hacking", "speed", "cooldown", "scanner", "portalnot"],
            cooldownTemplate: "Portal running hot. Cooldown in {0}s",
            // Recorded over two lines, the time as 03:47:34.
            burnoutTemplate: "Portal burned out. The Portal will reset in {0}.",
            effectSuffixes: ["applied"],
            items: table((levelledItems.union(unlevelledItems)).filter { !$0.hasPrefix("ITO EN") }.map { ($0, $0) }))

        // Seen in field recordings: notices, drone footer, result labels,
        // Bonus title and ten item names. The headers, the other messages
        // and the remaining names come from a translation sheet only.
        static let simplifiedChineseNames: [(String, String)] = [
                ("共振器", "Resonator"), ("XMP 能量炮", "XMP Burster"), ("破甲弹", "Ultra Strike"),
                ("能量塔护盾", "Portal Shield"), ("埃癸斯盾", "Aegis Shield"), ("多次入侵模组", "Multi-Hack"),
                ("SoftBank 超连结", "SoftBank Ultra Link"), ("储存胶囊", "Capsule"),
                ("动能储存胶囊", "Kinetic Capsule"), ("媒体", "Media"),
            ]

        static let simplifiedChinese = Pack(
            code: "zh-Hans",
            headers: [
                .init(phase: .command, words: ["命令频道"], matchesWithin: true),
                .init(phase: .presenting, words: ["接收符文序列"], matchesWithin: true),
                .init(phase: .completed, words: ["符文入侵完成"], matchesWithin: true),
                .init(phase: .input, words: ["开始"], requiresExactMatch: true),
            ],
            notices: ["简单入侵": .simple, "复杂入侵": .complex, "请求钥匙": .requestKey,
                      "没有钥匙": .noKey, "只有钥匙": .keysOnly, "指令无效": .invalid],
            droneFooter: "遥控机画面", hackingLabel: "入侵奖励", speedLabel: "速度奖励",
            bonusTitle: "奖励物品", bountyTitle: "已申领小目标",
            messageFragments: ["过热", "冷却", "扫描器", "不在行动范围"],
            cooldownTemplate: "能量塔过热。尚需{0}秒冷却。",
            // Recorded over two lines, the time as 03:29:05.
            burnoutTemplate: "能量塔过热故障。该能量塔将在 {0} 后重置。",
            effectSuffixes: ["已应用"],
            items: table(simplifiedChineseNames), leadingWords: leading(simplifiedChineseNames))

        // Seen in field recordings: notices except SIMPLE and INVALID, drone
        // footer, result labels, Bonus title, the cooldown message and eight
        // item names. The rest comes from a translation sheet only.
        static let japaneseNames: [(String, String)] = [
                ("レゾネーター", "Resonator"), ("XMPバースター", "XMP Burster"), ("ウルトラ ストライク", "Ultra Strike"),
                ("パワーキューブ", "Power Cube"), ("ポータル シールド", "Portal Shield"), ("Aegis シールド", "Aegis Shield"),
                ("ターレット", "Turret"), ("フォースアンプ", "Force Amp"), ("ヒートシンク", "Heat Sink"),
                ("マルチハック", "Multi-Hack"), ("リンクアンプ", "Link Amp"), ("SoftBank ウルトラリンク", "SoftBank Ultra Link"),
                ("ポータルキー", "Portal Key"), ("ハイパーキューブ", "Hypercube"), ("ADA リファクター", "ADA Refactor"),
                ("ジャービス ウイルス", "JARVIS Virus"), ("カプセル", "Capsule"), ("キネティックカプセル", "Kinetic Capsule"),
                ("メディア", "Media"),
            ]

        static let japanese = Pack(
            code: "ja",
            headers: [
                .init(phase: .command, words: ["コマンドチャンネル"], matchesWithin: true),
                .init(phase: .presenting, words: ["グリフを受信中"], matchesWithin: true),
                .init(phase: .completed, words: ["ハック完了"], matchesWithin: true),
            ],
            notices: ["simpleハック": .simple, "complexハック": .complex, "ポータルキーを要求": .requestKey,
                      "キーのみ": .keysOnly, "無効なコマンド": .invalid],
            droneFooter: "ドローンの映像", hackingLabel: "hackbonus", speedLabel: "speedbonus",
            bonusTitle: "ボーナスアイテム", bountyTitle: "依頼完了",
            messageFragments: ["ヒート状態", "クールダウン", "スキャナー", "有効範囲外"],
            cooldownTemplate: "ポータルはまだヒート状態です。クールダウンまで残り{0}秒",
            // Recorded over three lines, the time as 03:46:29
            // with the seconds' unit still after it.
            burnoutTemplate: "ポータルがバーンアウトしました。ポータルは {0} 秒後にリセットされます。",
            effectSuffixes: ["を適用しました"],
            items: table(japaneseNames), leadingWords: leading(japaneseNames))

        // From the translation sheet only; no recording yet. The sheet gives
        // 能量塔鑰匙 for Portal Key, which may be the inventory's name: English
        // "Portal Key" still matches.
        static let traditionalChineseNames: [(String, String)] = [
                ("共振器", "Resonator"), ("XMP 能量炮", "XMP Burster"), ("破甲彈", "Ultra Strike"),
                ("能量塔護盾", "Portal Shield"), ("埃癸斯盾", "Aegis Shield"), ("多次入侵模組", "Multi-Hack"),
                ("SoftBank 超連線", "SoftBank Ultra Link"), ("能量塔鑰匙", "Portal Key"),
                ("動能儲存膠囊", "Kinetic Capsule"), ("媒體", "Media"),
            ]

        static let traditionalChinese = Pack(
            code: "zh-Hant",
            headers: [
                .init(phase: .command, words: ["指令頻道"], matchesWithin: true),
                .init(phase: .presenting, words: ["接收glyph序列"], matchesWithin: true),
                .init(phase: .completed, words: ["符文入侵完成"], matchesWithin: true),
            ],
            notices: ["簡單入侵": .simple, "複雜入侵": .complex, "請求鑰匙": .requestKey,
                      "沒有鑰匙": .noKey, "僅獲取鑰匙": .keysOnly, "指令無效": .invalid],
            droneFooter: "遙控機畫面", hackingLabel: "入侵獎勵", speedLabel: "速度獎勵",
            bonusTitle: "獎勵物品", bountyTitle: "已申領小目標",
            messageFragments: ["過熱", "冷卻", "掃描器", "不在行動範圍"],
            cooldownTemplate: "能量塔過熱。尚需{0}秒冷卻。",
            // Recorded over two lines, the time as 03:46:52.
            burnoutTemplate: "能量塔過熱了，該能量塔將於{0}後重新啟動。",
            effectSuffixes: [], effectPrefixes: ["已使用"],
            items: table(traditionalChineseNames), leadingWords: leading(traditionalChineseNames))

        // From the translation sheet only; no recording yet. The sheet spells
        // 쉴드 for Portal Shield and 실드 for Aegis Shield, as given.
        static let koreanNames: [(String, String)] = [
                ("레저네이터", "Resonator"), ("XMP 버스터", "XMP Burster"), ("울트라 스트라이크", "Ultra Strike"),
                ("파워 큐브", "Power Cube"), ("포탈 쉴드", "Portal Shield"), ("이지스 실드", "Aegis Shield"),
                ("터렛", "Turret"), ("포스 앰프", "Force Amp"), ("히트 싱크", "Heat Sink"),
                ("멀티핵", "Multi-Hack"), ("링크 앰프", "Link Amp"), ("SoftBank 울트라 링크", "SoftBank Ultra Link"),
                ("포탈 키", "Portal Key"), ("하이퍼 큐브", "Hypercube"), ("ADA 리팩터", "ADA Refactor"),
                ("자비스 바이러스", "JARVIS Virus"), ("캡슐", "Capsule"), ("키네틱 캡슐", "Kinetic Capsule"),
                ("미디어", "Media"),
            ]

        static let korean = Pack(
            code: "ko",
            headers: [
                .init(phase: .command, words: ["명령채널"], matchesWithin: true),
                .init(phase: .presenting, words: ["글리프시퀀스"], matchesWithin: true),
                .init(phase: .completed, words: ["해킹완료"], matchesWithin: true),
            ],
            notices: ["간단한해킹": .simple, "복잡한해킹": .complex, "키요청": .requestKey,
                      "키없음": .noKey, "키만": .keysOnly, "잘못된명령": .invalid],
            droneFooter: "드론화면", hackingLabel: "해킹보너스", speedLabel: "속도보너스",
            bonusTitle: "보너스아이템", bountyTitle: "현상금완료",
            messageFragments: ["과열", "냉각", "스캐너", "범위벗어남"],
            cooldownTemplate: "포탈 과열! 필요 냉각 시간: {0}초",
            // Recorded over two lines, the time as 03:46:11.
            burnoutTemplate: "포털이 번아웃되었습니다. 포털이 {0} 후에 초기화됩니다.",
            effectSuffixes: ["이(가)적용되었습니다"],
            items: table(koreanNames), leadingWords: leading(koreanNames))
    }
}
