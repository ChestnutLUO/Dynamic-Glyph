import Foundation
import Testing
@testable import GlyphRecognition

@Suite("Countdown text")
struct CountdownTextTests {
    /// Each pack's message as Vision reads it, `#` for the number.
    static let messages: [(GameLanguage, String, String)] = [
        (.english, "Portal running hot. Cooldown in #s", "en"),
        (.japanese, "ポータルはまだヒート状態です。クールダウンまで残り#秒", "ja"),
        (.korean, "포탈 과열! 필요 냉각 시간: #초", "ko"),
        (.traditionalChinese, "能量塔過熱。尚需#秒冷卻。", "zh-Hant"),
        (.simplifiedChinese, "能量塔过热。尚需#秒冷却。", "zh-Hans"),
    ]

    /// Each pack's burnout message, `#` for the time, where the game's text
    /// and how it puts the time in are known: the English template, and the
    /// Simplified Chinese message as a recording showed it.
    static let burnoutMessages: [(GameLanguage, String, String)] = [
        (.english, "Portal burned out. The Portal will reset in #.", "en"),
        (.simplifiedChinese, "能量塔过热故障。该能量塔将在 # 后重置。", "zh-Hans"),
        (.traditionalChinese, "能量塔過熱了，該能量塔將於#後重新啟動。", "zh-Hant"),
        (.japanese, "ポータルがバーンアウトしました。ポータルは # 秒後にリセットされます。", "ja"),
        (.korean, "포털이 번아웃되었습니다. 포털이 # 후에 초기화됩니다.", "ko"),
    ]

    /// Times as the burnout message may state them, readable or not.
    static let burnoutTimes = ["03:29:05", "3:29:05", "00:00:01", "04:00:00", "23:59:59", "０３：２９：０５", "03:29",
                               "03:29:5", "24:00:00", "00:00:00", "03:60:05", "03:29:60", "103:29:05", "03:29:051",
                               "03.29.05", "03:29 :05", "O3:29:05", ""]

    /// Every string these tests read, for the C++ comparison.
    static var strings: [String] {
        var strings: [String] = []
        for (_, message, _) in messages {
            for value in ["1", "7", "42", "118", "300", "301", "999", "0", "05", "1000", "1185", "25", "425", "１５１", "1⁵", ""] {
                strings.append(message.replacingOccurrences(of: "#", with: value))
                strings.append(message.replacingOccurrences(of: "#s", with: value).replacingOccurrences(of: "#", with: value))
            }
        }
        strings += ["PORTAL RUNNING HOT  COOLDOWN IN 91S", "Portal running hot. Cooldown in 91 s",
                    "ポータルはまだヒート状態です。クー ルダウンまで残り151秒", "ルダウンまで残り23秒",
                    "ポータルが熱いです。あと 120 秒お待ちください。", "能量塔很热！请等待 120 秒。",
                    "Portal not in range", "Drone running hot. 42 seconds remaining.", "118s",
                    "59:58", "0:00", "60:01", "5:60", "123:00", "59:5", "５９:５８", "59:58:00", " 9:05 ",
                    "59:39*", "59:37'", "* 59:12' ", "59:58 s", "•59:12", "--:--"]
        for (_, message, _) in burnoutMessages {
            strings += burnoutTimes.map { message.replacingOccurrences(of: "#", with: $0) }
        }
        strings += ["能量塔过热故障。该能量塔将在 03:29:05 后重置。 03:29:05", "03:29:05 能量塔过热故障。该能量塔将在 03:29:05 后重置。",
                    "PORTAL BURNED OUT THE PORTAL WILL RESET IN 3:29:05", "Portal burned out. The Portal will reset in 03:29:05s",
                    "Portal burned out. It may take significant time for the Portal to reset.",
                    "能量塔过热故障。该能量塔将在", "03:29:05 后重置。", "03:29:05"]
        return strings
    }

    @Test("Each language's cooldown message gives its seconds, with one, two and three digits")
    func everyLanguage() {
        for (language, message, code) in Self.messages {
            let text = GameText(language)
            for seconds in [1, 7, 42, 91, 118, 300, 301, 999] {
                let reading = text.cooldown(message.replacingOccurrences(of: "#", with: "\(seconds)"))
                #expect(reading?.seconds == seconds && reading?.language == code, "\(code) \(seconds)")
            }
            #expect(text.cooldown("Portal running hot. Cooldown in 118s")?.language == "en", "English stays readable")
        }
    }

    @Test("Case, spaces, punctuation, full-width digits and a Japanese message read over two lines")
    func looseForms() {
        let english = GameText(.english)
        #expect(english.cooldown("PORTAL RUNNING HOT  COOLDOWN IN 91S")?.seconds == 91)
        #expect(english.cooldown("Portal running hot. Cooldown in 91 s")?.seconds == 91)
        let japanese = GameText(.japanese)
        #expect(japanese.cooldown("ポータルはまだヒート状態です。クー ルダウンまで残り151秒")?.seconds == 151)
        #expect(japanese.cooldown("｜ポータルはまだヒート状態です。クールダウンまで残り１５１秒")?.seconds == 151)
    }

    @Test("The unit must follow the number: 5 read for s is no message, nor are 0, a leading zero and four digits")
    func refusals() {
        let english = GameText(.english)
        for text in ["Portal running hot. Cooldown in 1185", "Portal running hot. Cooldown in 25",
                     "Portal running hot. Cooldown in 425", "Portal running hot. Cooldown in 0s",
                     "Portal running hot. Cooldown in 05s", "Portal running hot. Cooldown in 1000s",
                     "Portal running hot. Cooldown in s", "Portal running hot. Cooldown in 11Bs",
                     "Portal running hot. Cooldown in 1⁵s"] {
            #expect(english.cooldown(text) == nil, "\(text)")
        }
        let chinese = GameText(.simplifiedChinese)
        #expect(chinese.cooldown("能量塔过热。尚需秒冷却。") == nil)
        #expect(chinese.cooldown("能量塔过热。尚需三十秒冷却。") == nil)
        #expect(chinese.cooldown("能量塔过热。尚需1000秒冷却。") == nil)
    }

    @Test("Near misses and the game's other banners are no cooldown message")
    func nearMisses() {
        let english = GameText(.english)
        for text in ["Portal running hot.", "Cooldown in 118s", "Portal running hot. Cooldown in 118s left",
                     "Portal running hot Cooldown 118s", "Portal not in range", "Portal burned out",
                     "Drone running hot. 42 seconds remaining.", "Hack acquired 3 items", "REQUEST KEY", "118s"] {
            #expect(english.cooldown(text) == nil, "\(text)")
        }
        let japanese = GameText(.japanese)
        #expect(japanese.cooldown("ルダウンまで残り23秒") == nil, "half the message")
        #expect(japanese.cooldown("ポータルが熱いです。あと 120 秒お待ちください。") == nil,
                "another wording with a number and a unit is not the message")
        #expect(GameText(.simplifiedChinese).cooldown("能量塔很热！请等待 120 秒。") == nil)
        #expect(GameText(.korean).cooldown("포탈 과열! 필요 냉각 시간: 42") == nil, "no unit")
        // A language's message is read only with that language's pack.
        #expect(english.cooldown("能量塔过热。尚需42秒冷却。") == nil)
    }

    @Test("A template without {0}, or with nothing after it, matches nothing")
    func templates() {
        #expect(GameText.templateParts("Cooldown in {0}s")! == ("cooldownin", "s"))
        #expect(GameText.templateParts("Cooldown in {0}") == nil)
        #expect(GameText.templateParts("Cooldown") == nil)
        #expect(GameText.templateParts("") == nil)
        #expect(GameText(.english).tables.first?.cooldownSuffix == "s")
    }

    @Test("The drone timer: minutes and seconds up to 60:00, never 0:00 or malformed text")
    func droneTimer() {
        let cases: [(String, Int?)] = [
            ("59:58", 3598), ("59:12", 3552), ("0:42", 42), ("1:00", 60), ("60:00", 3600), (" 9:05 ", 545),
            ("0:01", 1), ("0:00", nil), ("00:00", nil), ("60:01", nil), ("61:00", nil), ("5:60", nil),
            ("123:00", nil), ("59:5", nil), ("5958", nil), (":58", nil), ("59:58s", nil), ("MOVE 59:58", nil),
            ("５９:５８", nil), ("59.58", nil), ("", nil), ("59:58:00", nil),
            // Stray marks Vision added beside the map's markers (a recording).
            ("59:39*", 3579), ("59:37'", 3577), ("* 59:12' ", 3552), ("59:58 s", nil), ("•59:12", nil), ("--:--", nil),
        ]
        for (text, seconds) in cases {
            #expect(GameText.droneTimerSeconds(text) == seconds, "\(text)")
            #expect(GameText(.japanese).droneTimerSeconds(text) == seconds, "\(text)")
        }
    }

    @Test("The burnout message gives the seconds until the portal resets, from hours, minutes and seconds")
    func burnout() {
        for (language, message, code) in Self.burnoutMessages {
            let text = GameText(language)
            for (time, seconds) in [("03:29:05", 12_545), ("3:29:05", 12_545), ("00:00:01", 1), ("04:00:00", 14_400),
                                    ("23:59:59", 86_399), ("０３：２９：０５", 12_545)] {
                let reading = text.burnout(message.replacingOccurrences(of: "#", with: time))
                #expect(reading?.seconds == seconds && reading?.language == code, "\(code) \(time)")
                #expect(text.cooldown(message.replacingOccurrences(of: "#", with: time)) == nil, "\(code) is no cooldown")
            }
        }
        // As Vision read the recording's two lines, joined top to bottom.
        #expect(GameText(.simplifiedChinese).burnout("能量塔过热故障。该能量塔将在 03:29:05 后重置。")?.seconds == 12_545)
        #expect(GameText(.english).burnout("PORTAL BURNED OUT THE PORTAL WILL RESET IN 3:29:05")?.seconds == 12_545)
        #expect(GameText(.japanese).burnout("Portal burned out. The Portal will reset in 03:29:05.")?.language == "en",
                "English stays readable")
    }

    @Test("A burnout time must be whole and real, with the message's own text on both sides")
    func burnoutRefusals() {
        for (language, message, code) in Self.burnoutMessages {
            let text = GameText(language)
            for time in ["03:29", "03:29:5", "24:00:00", "00:00:00", "03:60:05", "03:29:60", "103:29:05", "03:29:051",
                         "03.29.05", "03:29 :05", "O3:29:05", ""] {
                #expect(text.burnout(message.replacingOccurrences(of: "#", with: time)) == nil, "\(code) \(time)")
            }
        }
        let english = GameText(.english)
        #expect(english.burnout("Portal burned out. The Portal will reset in 03:29:05s") == nil, "nothing after the time")
        #expect(english.burnout("Portal burned out. It may take significant time for the Portal to reset.") == nil,
                "the message without a time gives none")
        #expect(english.burnout("Portal running hot. Cooldown in 118s") == nil)
        #expect(english.burnout("03:29:05") == nil)
        let chinese = GameText(.simplifiedChinese)
        #expect(chinese.burnout("能量塔过热故障。该能量塔将在") == nil, "half the message")
        #expect(chinese.burnout("03:29:05 后重置。") == nil, "the other half")
        #expect(chinese.burnout("能量塔过热故障。该能量塔将在 03:29:05 后重置。 03:29:05") == nil)
        #expect(chinese.burnout("能量塔过热。尚需42秒冷却。") == nil)
    }

    @Test("Every game language has the burnout message, as the session showed it with its time as a clock")
    func burnoutLanguages() {
        for language in GameLanguage.allCases {
            let own = GameText(language).tables.first { $0.code == language.rawValue }
            #expect(own?.burnoutPrefix.isEmpty == false, "\(language)")
        }
        // The session's messages, as the frames show them; the Japanese one
        // keeps the seconds' unit after the clock.
        for (language, message, seconds) in [
            (GameLanguage.english, "Portal burned out. The Portal will reset in 03:47:34.", 13_654),
            (.simplifiedChinese, "能量塔过热故障。该能量塔将在 03:47:11 后重置。", 13_631),
            (.traditionalChinese, "能量塔過熱了，該能量塔將於03:46:52後重新啟動。", 13_612),
            (.japanese, "ポータルがバーンアウトしました。ポ ータルは 03:46:29 秒後にリセットされます。", 13_589),
            (.korean, "포털이 번아웃되었습니다. 포털이 03:46:11 후에 초기화됩니다.", 13_571),
        ] {
            #expect(GameText(language).burnout(message)?.seconds == seconds, "\(language)")
            #expect(GameText(.english).burnout(message) == nil || language == .english, "\(language) needs its own pack")
        }
        #expect(GameText(.english).tables.first?.burnoutSuffix == "", "the English time ends the message")
        #expect(GameText.clockTemplateParts("{0} later") == nil, "nothing before the time")
        #expect(GameText.clockTemplateParts("Reset in {0}")! == ("resetin", ""))
    }
}
