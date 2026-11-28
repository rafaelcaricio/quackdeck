import Foundation
import SwiftUI

enum VetbookTier: String, Sendable, Equatable {
    case bronze
    case silver
    case gold
    case icon

    var displayLabel: String {
        switch self {
        case .bronze: return "BRONZE"
        case .silver: return "SILVER"
        case .gold: return "GOLD"
        case .icon: return "ICON"
        }
    }

    var accentHex: UInt32 {
        switch self {
        case .bronze: return 0xcd7f32
        case .silver: return 0xc7d2e0
        case .gold: return 0xffd23f
        case .icon: return 0x2ff0e6
        }
    }

    var secondaryHex: UInt32 {
        switch self {
        case .bronze: return 0x7c4a1d
        case .silver: return 0x6f7c91
        case .gold: return 0xff7a2f
        case .icon: return 0xff2fa8
        }
    }

    var accentColor: Color { Color(hex: accentHex) }
    var secondaryColor: Color { Color(hex: secondaryHex) }
}

struct VetbookMood: Sendable, Equatable {
    let key: String
    let title: String
    let subtitle: String
    let stamp: String
    let stampSub: String
    let accentHex: UInt32
    let isHealthy: Bool

    var color: Color { Color(hex: accentHex) }
}

struct VetbookAttribute: Sendable, Equatable, Identifiable {
    let code: String
    let value: Int
    var id: String { code }
}

struct VetbookRatings: Sendable, Equatable {
    let overall: Int
    let position: String
    let personality: String
    let starSign: String?
    let tier: VetbookTier
    let attributes: [VetbookAttribute]

    func value(forCode code: String) -> Int? {
        attributes.first { $0.code == code }?.value
    }
}

struct VetbookBadge: Sendable, Equatable, Identifiable {
    let key: String
    let glyph: String
    let name: String
    let tier: Int // 1 common ... 3 rare
    let accentHex: UInt32
    let ruleDescription: String
    let isUnlocked: Bool
    let progress: Double // 0 ... 1
    let progressText: String

    var id: String { key }
    var color: Color { Color(hex: accentHex) }
}

enum VetbookXRayLens: String, CaseIterable, Sendable, Equatable {
    case status
    case heat
    case work
    case travel
    case swaps

    var title: String {
        switch self {
        case .status: return "STATUS"
        case .heat: return "HEAT"
        case .work: return "WORK"
        case .travel: return "TRAVEL"
        case .swaps: return "SWAPS"
        }
    }
}

enum VetbookSymmetryMode: String, CaseIterable, Sendable, Equatable {
    case swapSafeAvgMa
    case rawWorkAh

    var title: String {
        switch self {
        case .swapSafeAvgMa: return "AVG mA (SWAP-SAFE)"
        case .rawWorkAh: return "RAW"
        }
    }

    var shortTitle: String {
        switch self {
        case .swapSafeAvgMa: return "AVG mA"
        case .rawWorkAh: return "RAW Ah"
        }
    }
}

struct BilateralLegPair: Sendable, Equatable, Identifiable {
    let key: String
    let shortLabel: String
    let fullLabel: String
    let leftId: UInt8
    let rightId: UInt8
    let leftValue: Double
    let rightValue: Double
    let skewPercent: Double
    let unit: String

    var id: String { key }
}

enum MasterCautionSeverity: Int, Sendable, Equatable, Comparable {
    case nominal = 0
    case caution = 1
    case fault = 2

    static func < (lhs: MasterCautionSeverity, rhs: MasterCautionSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct MasterCautionLamp: Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let valueText: String
    let detailText: String
    let severity: MasterCautionSeverity
    let targetJointId: UInt8?
}

struct VetbookRecordCartridge: Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let valueText: String
    let detailText: String
    let accentHex: UInt32
}

enum VetbookAnalytics {
    private static let zodiacThresholds: [((month: Int, day: Int), String)] = [
        ((1, 20), "Capricorn"), ((2, 19), "Aquarius"), ((3, 20), "Pisces"), ((4, 20), "Aries"),
        ((5, 21), "Taurus"), ((6, 21), "Gemini"), ((7, 22), "Cancer"), ((8, 23), "Leo"),
        ((9, 23), "Virgo"), ((10, 23), "Libra"), ((11, 22), "Scorpio"), ((12, 22), "Sagittarius"),
        ((12, 32), "Capricorn")
    ]

    private static let legPairs: [(key: String, shortLabel: String, fullLabel: String, leftId: UInt8, rightId: UInt8)] = [
        ("hip_yaw", "HIP Y", "Hip Yaw", 20, 10),
        ("hip_roll", "HIP R", "Hip Roll", 21, 11),
        ("hip_pitch", "HIP P", "Hip Pitch", 22, 12),
        ("knee", "KNEE", "Knee", 23, 13),
        ("ankle", "ANKLE", "Ankle", 24, 14)
    ]

    // MARK: - Mood & Ratings

    static func mood(for book: Vetbook) -> VetbookMood {
        let life = book.life
        let awakeHours = life.powered_s / 3600.0
        let walkingHours = life.walking_s / 3600.0
        let sittingHours = life.sitting_s / 3600.0
        let inHandsHours = life.in_hands_s / 3600.0
        let singingHours = life.singing_s / 3600.0
        let thereminHours = life.theremin_s / 3600.0

        let trippedJoints = book.motors.filter { $0.wear.trips.total > 0 }.map { formatJointName($0.joint) }
        if !trippedJoints.isEmpty {
            let preview = trippedJoints.prefix(2).joined(separator: ", ") + (trippedJoints.count > 2 ? " and more" : "")
            return VetbookMood(
                key: "vet",
                title: "Vet time!",
                subtitle: "\(preview) wants a check-up",
                stamp: "VET?",
                stampSub: "CHECK-UP",
                accentHex: 0xffd23f,
                isHealthy: false
            )
        }

        if let hotMotor = book.motors.first(where: { $0.wear.hot_s > 0 }) {
            return VetbookMood(
                key: "hot",
                title: "Running hot",
                subtitle: "the \(formatJointName(hotMotor.joint)) gets toasty",
                stamp: "HOT!",
                stampSub: "COOL DOWN",
                accentHex: 0xff4b3a,
                isHealthy: true
            )
        }

        let servosReplaced = totalServosReplaced(in: book)
        if servosReplaced >= 3 {
            return VetbookMood(
                key: "bionic",
                title: "Bionic duck",
                subtitle: "\(servosReplaced) new servos and counting",
                stamp: "BIONIC",
                stampSub: "UPGRADED",
                accentHex: 0x2ff0e6,
                isHealthy: true
            )
        }

        if awakeHours < 1.0 {
            return VetbookMood(
                key: "egg",
                title: "Fresh out of the egg",
                subtitle: "a brand new duckling",
                stamp: "NEW!",
                stampSub: "HELLO WORLD",
                accentHex: 0x4ce08a,
                isHealthy: true
            )
        }

        if walkingHours >= 1.0 && Double(life.falls) / walkingHours > 2.0 {
            return VetbookMood(
                key: "clumsy",
                title: "Clumsy but happy",
                subtitle: "falls down, gets back up",
                stamp: "OOPS!",
                stampSub: "STILL SMILING",
                accentHex: 0xff2fa8,
                isHealthy: true
            )
        }

        if life.distance_m >= 10_000 {
            return VetbookMood(
                key: "globetrotter",
                title: "Globetrotter",
                subtitle: String(format: "%.1f km on its little feet", life.distance_m / 1000.0),
                stamp: "WOW!",
                stampSub: "FAR AND WIDE",
                accentHex: 0x2ff0e6,
                isHealthy: true
            )
        }

        if awakeHours > 0 && (inHandsHours / awakeHours) > 0.25 {
            return VetbookMood(
                key: "lap",
                title: "Lap duck",
                subtitle: "happiest in someone's hands",
                stamp: "CUDDLY",
                stampSub: "CERTIFIED",
                accentHex: 0xff2fa8,
                isHealthy: true
            )
        }

        if life.songs >= 10 || (singingHours + thereminHours) >= 0.5 {
            return VetbookMood(
                key: "rockstar",
                title: "Rockstar",
                subtitle: "sings for anyone who listens",
                stamp: "ENCORE",
                stampSub: "ON TOUR",
                accentHex: 0xff2fa8,
                isHealthy: true
            )
        }

        if sittingHours > 1.0 && sittingHours > 2.0 * walkingHours {
            return VetbookMood(
                key: "couch",
                title: "Couch potato",
                subtitle: "sits more than it walks",
                stamp: "COMFY",
                stampSub: "NO RUSH",
                accentHex: 0xff7a2f,
                isHealthy: true
            )
        }

        if awakeHours >= 500 {
            return VetbookMood(
                key: "old",
                title: "Old soul",
                subtitle: String(format: "%.0f hours of wisdom", awakeHours),
                stamp: "WISE",
                stampSub: "VETERAN",
                accentHex: 0xffd23f,
                isHealthy: true
            )
        }

        return VetbookMood(
            key: "healthy",
            title: "Feeling great!",
            subtitle: "healthy as a duck",
            stamp: "OK!",
            stampSub: "HEALTHY ♡",
            accentHex: 0x4ce08a,
            isHealthy: true
        )
    }

    static func personality(for book: Vetbook) -> String {
        let life = book.life
        let walkingHours = life.walking_s / 3600.0
        let standingHours = life.standing_s / 3600.0
        let sittingHours = life.sitting_s / 3600.0
        let inHandsHours = life.in_hands_s / 3600.0
        let singingHours = life.singing_s / 3600.0
        let thereminHours = life.theremin_s / 3600.0
        let skillsCount = Double(life.skills.values.reduce(0, +))
        let performing = singingHours + thereminHours + 0.02 * skillsCount

        let shares: [(String, Double)] = [
            ("an adventurer", walkingHours),
            ("a people duck", inHandsHours * 1.5),
            ("a philosopher", standingHours * 0.8),
            ("a napper", sittingHours),
            ("a performer", performing * 3.0)
        ]

        guard let best = shares.max(by: { $0.1 < $1.1 }), best.1 > 0 else {
            return "a mystery"
        }
        return best.0
    }

    static func starSign(opened: UInt64) -> String? {
        guard opened >= Vetbook.validNtpTimestampFloor else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(opened))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let comps = calendar.dateComponents([.month, .day], from: date)
        guard let month = comps.month, let day = comps.day else { return nil }
        for (cutoff, sign) in zodiacThresholds {
            if month < cutoff.month || (month == cutoff.month && day < cutoff.day) {
                return sign
            }
        }
        return "Capricorn"
    }

    static func rating(value: Double, scale: Double) -> Int {
        guard scale > 0, value.isFinite else { return 40 }
        let raw = 40.0 + 59.0 * (1.0 - exp(-max(0.0, value) / scale))
        return min(99, max(40, Int(raw.rounded())))
    }

    static func ratings(for book: Vetbook) -> VetbookRatings {
        let life = book.life
        let awakeHours = life.powered_s / 3600.0
        let skillsUsed = Double(life.skills.values.reduce(0, +))
        let topSpeed = life.highs[VetbookKey.topSpeedMps] ?? 0
        let walkStreak = life.highs[VetbookKey.walkStreakM] ?? 0
        let tiltSurvived = life.highs[VetbookKey.tiltSurvivedDeg] ?? 0

        let balAvg = (Double(rating(value: walkStreak, scale: 80)) + Double(rating(value: tiltSurvived, scale: 20))) / 2.0

        let attrs = [
            VetbookAttribute(code: "SPD", value: rating(value: topSpeed, scale: 0.25)),
            VetbookAttribute(code: "WLK", value: rating(value: life.distance_m, scale: 5000)),
            VetbookAttribute(code: "HUG", value: rating(value: Double(life.pickups + life.pets), scale: 150)),
            VetbookAttribute(code: "BAL", value: Int(balAvg.rounded())),
            VetbookAttribute(code: "TRK", value: rating(value: skillsUsed, scale: 60)),
            VetbookAttribute(code: "STA", value: rating(value: awakeHours, scale: 100))
        ]

        let overall = Int((Double(attrs.map(\.value).reduce(0, +)) / Double(attrs.count)).rounded())
        let tier: VetbookTier = {
            if awakeHours >= 500 && overall >= 80 { return .icon }
            if overall >= 75 { return .gold }
            if overall >= 65 { return .silver }
            return .bronze
        }()

        let pers = personality(for: book)
        let position: String = {
            switch pers {
            case "an adventurer": return "ADV"
            case "a people duck": return "CUD"
            case "a philosopher": return "PHI"
            case "a napper": return "NAP"
            case "a performer": return "SHO"
            default: return "???"
            }
        }()

        return VetbookRatings(
            overall: overall,
            position: position,
            personality: pers,
            starSign: starSign(opened: book.opened),
            tier: tier,
            attributes: attrs
        )
    }

    // MARK: - Badges (All 27 from upstream traits.py)

    static func badges(for book: Vetbook) -> [VetbookBadge] {
        let life = book.life
        let t = life.tallies
        let hi = life.highs
        let lo = life.lows
        let awakeHours = life.powered_s / 3600.0
        let spins = Int((life.turned_rad / (2.0 * .pi)).rounded())
        let replaced = totalServosReplaced(in: book)

        func progress(_ current: Double, target: Double) -> Double {
            guard target > 0 else { return 0 }
            return min(1.0, max(0.0, current / target))
        }

        let closestMm = lo[VetbookKey.closestMm] ?? 0
        let videoHours = (t[VetbookKey.videoS] ?? 0) / 3600.0
        let remoteVisits = t[VetbookKey.remoteVisits] ?? 0

        let list: [VetbookBadge] = [
            VetbookBadge(
                key: "marathon",
                glyph: "✦",
                name: "Marathon",
                tier: 3,
                accentHex: 0xff2fa8,
                ruleDescription: "Walk 42,195 m total distance",
                isUnlocked: life.distance_m >= 42_195,
                progress: progress(life.distance_m, target: 42_195),
                progressText: String(format: "%.0f / 42,195 m", life.distance_m)
            ),
            VetbookBadge(
                key: "first_steps",
                glyph: "♡",
                name: "First steps",
                tier: 1,
                accentHex: 0xff2fa8,
                ruleDescription: "Walk between 10 m and 42,195 m",
                isUnlocked: life.distance_m >= 10 && life.distance_m < 42_195,
                progress: life.distance_m >= 42_195 ? 1.0 : progress(life.distance_m, target: 10),
                progressText: String(format: "%.1f / 10 m", min(life.distance_m, 10))
            ),
            VetbookBadge(
                key: "stuntduck",
                glyph: "☄",
                name: "Stuntduck",
                tier: 2,
                accentHex: 0xff2fa8,
                ruleDescription: "Survive 100 recorded falls",
                isUnlocked: life.falls >= 100,
                progress: progress(Double(life.falls), target: 100),
                progressText: "\(life.falls) / 100 falls"
            ),
            VetbookBadge(
                key: "soft",
                glyph: "❀",
                name: "Soft landings",
                tier: 2,
                accentHex: 0x4ce08a,
                ruleDescription: "Ride down 20 soft landings",
                isUnlocked: life.soft_landings >= 20,
                progress: progress(Double(life.soft_landings), target: 20),
                progressText: "\(life.soft_landings) / 20"
            ),
            VetbookBadge(
                key: "cuddles",
                glyph: "♡",
                name: "Cuddle magnet",
                tier: 2,
                accentHex: 0xff2fa8,
                ruleDescription: "Get picked up 100 times",
                isUnlocked: life.pickups >= 100,
                progress: progress(Double(life.pickups), target: 100),
                progressText: "\(life.pickups) / 100"
            ),
            VetbookBadge(
                key: "good_duck",
                glyph: "✿",
                name: "Good duck",
                tier: 1,
                accentHex: 0xff7a2f,
                ruleDescription: "Receive 50 recorded pets",
                isUnlocked: life.pets >= 50,
                progress: progress(Double(life.pets), target: 50),
                progressText: "\(life.pets) / 50"
            ),
            VetbookBadge(
                key: "chorister",
                glyph: "♪",
                name: "Chorister",
                tier: 2,
                accentHex: 0x2ff0e6,
                ruleDescription: "Join 10 chorale songs",
                isUnlocked: life.songs >= 10,
                progress: progress(Double(life.songs), target: 10),
                progressText: "\(life.songs) / 10"
            ),
            VetbookBadge(
                key: "spinner",
                glyph: "↻",
                name: "Spinner",
                tier: 2,
                accentHex: 0x2ff0e6,
                ruleDescription: "Turn 1,000 full rotations while walking",
                isUnlocked: spins >= 1000,
                progress: progress(Double(spins), target: 1000),
                progressText: "\(spins) / 1,000 turns"
            ),
            VetbookBadge(
                key: "transplant",
                glyph: "✚",
                name: "Transplant survivor",
                tier: 1,
                accentHex: 0xff7a2f,
                ruleDescription: "Have at least 1 servo replaced",
                isUnlocked: replaced >= 1,
                progress: replaced >= 1 ? 1.0 : 0.0,
                progressText: "\(replaced) / 1 swap"
            ),
            VetbookBadge(
                key: "upgrades",
                glyph: "★",
                name: "Upgrade addict",
                tier: 1,
                accentHex: 0x4ce08a,
                ruleDescription: "Install 10 software updates",
                isUnlocked: life.updates >= 10,
                progress: progress(Double(life.updates), target: 10),
                progressText: "\(life.updates) / 10"
            ),
            VetbookBadge(
                key: "old_timer",
                glyph: "☀",
                name: "Old timer",
                tier: 2,
                accentHex: 0xffd23f,
                ruleDescription: "Reach 100 hours powered on",
                isUnlocked: awakeHours >= 100,
                progress: progress(awakeHours, target: 100),
                progressText: String(format: "%.1f / 100 h", awakeHours)
            ),
            VetbookBadge(
                key: "night_owl",
                glyph: "☾",
                name: "Night owl",
                tier: 2,
                accentHex: 0xffd23f,
                ruleDescription: "Keep flashlight on for 1 hour",
                isUnlocked: (t[VetbookKey.flashlightS] ?? 0) >= 3600,
                progress: progress(t[VetbookKey.flashlightS] ?? 0, target: 3600),
                progressText: String(format: "%.0f / 60 min", (t[VetbookKey.flashlightS] ?? 0) / 60.0)
            ),
            VetbookBadge(
                key: "paparazzi",
                glyph: "◉",
                name: "Paparazzi",
                tier: 2,
                accentHex: 0xff2fa8,
                ruleDescription: "Capture 100 camera snapshots",
                isUnlocked: (t[VetbookKey.photos] ?? 0) >= 100,
                progress: progress(t[VetbookKey.photos] ?? 0, target: 100),
                progressText: String(format: "%.0f / 100", t[VetbookKey.photos] ?? 0)
            ),
            VetbookBadge(
                key: "influencer",
                glyph: "✧",
                name: "Influencer",
                tier: 3,
                accentHex: 0x2ff0e6,
                ruleDescription: "10 hours streamed video or 50 remote visits",
                isUnlocked: (t[VetbookKey.videoS] ?? 0) >= 36_000 || remoteVisits >= 50,
                progress: max(progress(videoHours, target: 10), progress(remoteVisits, target: 50)),
                progressText: String(format: "%.1f h / 10 h", videoHours)
            ),
            VetbookBadge(
                key: "explorer",
                glyph: "⌖",
                name: "Explorer",
                tier: 2,
                accentHex: 0x4ce08a,
                ruleDescription: "Scan 500 m² of new surfaces with ToF",
                isUnlocked: (t[VetbookKey.surfaceM2] ?? 0) >= 500,
                progress: progress(t[VetbookKey.surfaceM2] ?? 0, target: 500),
                progressText: String(format: "%.0f / 500 m²", t[VetbookKey.surfaceM2] ?? 0)
            ),
            VetbookBadge(
                key: "nosy",
                glyph: "◎",
                name: "Nosy",
                tier: 1,
                accentHex: 0xff7a2f,
                ruleDescription: "Spot something within 30 mm on ToF",
                isUnlocked: closestMm > 0 && closestMm <= 30,
                progress: closestMm > 0 ? (closestMm <= 30 ? 1.0 : min(0.95, 30.0 / closestMm)) : 0,
                progressText: closestMm > 0 ? String(format: "%.0f mm (goal ≤30)", closestMm) : "No reading"
            ),
            VetbookBadge(
                key: "upside_down",
                glyph: "⇅",
                name: "Upside-down champ",
                tier: 2,
                accentHex: 0xff2fa8,
                ruleDescription: "Spend 10 minutes upside down",
                isUnlocked: (t[VetbookKey.upsideDownS] ?? 0) >= 600,
                progress: progress(t[VetbookKey.upsideDownS] ?? 0, target: 600),
                progressText: String(format: "%.1f / 10 min", (t[VetbookKey.upsideDownS] ?? 0) / 60.0)
            ),
            VetbookBadge(
                key: "speed",
                glyph: "⚡",
                name: "Speed demon",
                tier: 3,
                accentHex: 0xffd23f,
                ruleDescription: "Hit 0.40 m/s top ground speed",
                isUnlocked: (hi[VetbookKey.topSpeedMps] ?? 0) >= 0.4,
                progress: progress(hi[VetbookKey.topSpeedMps] ?? 0, target: 0.4),
                progressText: String(format: "%.2f / 0.40 m/s", hi[VetbookKey.topSpeedMps] ?? 0)
            ),
            VetbookBadge(
                key: "steady",
                glyph: "✓",
                name: "Steady feet",
                tier: 2,
                accentHex: 0x4ce08a,
                ruleDescription: "Walk 100 m streak without a fall",
                isUnlocked: (hi[VetbookKey.walkStreakM] ?? 0) >= 100,
                progress: progress(hi[VetbookKey.walkStreakM] ?? 0, target: 100),
                progressText: String(format: "%.0f / 100 m", hi[VetbookKey.walkStreakM] ?? 0)
            ),
            VetbookBadge(
                key: "balance",
                glyph: "⚖",
                name: "Balance master",
                tier: 3,
                accentHex: 0x2ff0e6,
                ruleDescription: "Recover from a 45° tilt without falling",
                isUnlocked: (hi[VetbookKey.tiltSurvivedDeg] ?? 0) >= 45,
                progress: progress(hi[VetbookKey.tiltSurvivedDeg] ?? 0, target: 45),
                progressText: String(format: "%.0f° / 45°", hi[VetbookKey.tiltSurvivedDeg] ?? 0)
            ),
            VetbookBadge(
                key: "tornado",
                glyph: "@",
                name: "Tornado",
                tier: 2,
                accentHex: 0x2ff0e6,
                ruleDescription: "Spin at 720°/s (2 turns/sec)",
                isUnlocked: (hi[VetbookKey.spinDps] ?? 0) >= 720,
                progress: progress(hi[VetbookKey.spinDps] ?? 0, target: 720),
                progressText: String(format: "%.0f / 720 °/s", hi[VetbookKey.spinDps] ?? 0)
            ),
            VetbookBadge(
                key: "chatterbox",
                glyph: "♫",
                name: "Chatterbox",
                tier: 1,
                accentHex: 0xff2fa8,
                ruleDescription: "Play 500 voice sounds",
                isUnlocked: (t[VetbookKey.sounds] ?? 0) >= 500,
                progress: progress(t[VetbookKey.sounds] ?? 0, target: 500),
                progressText: String(format: "%.0f / 500", t[VetbookKey.sounds] ?? 0)
            ),
            VetbookBadge(
                key: "blabbermouth",
                glyph: "◡",
                name: "Blabbermouth",
                tier: 1,
                accentHex: 0xff7a2f,
                ruleDescription: "Flap beak past halfway 1,000 times",
                isUnlocked: (t[VetbookKey.beakFlaps] ?? 0) >= 1000,
                progress: progress(t[VetbookKey.beakFlaps] ?? 0, target: 1000),
                progressText: String(format: "%.0f / 1,000", t[VetbookKey.beakFlaps] ?? 0)
            ),
            VetbookBadge(
                key: "fashionista",
                glyph: "✂",
                name: "Fashionista",
                tier: 1,
                accentHex: 0xff2fa8,
                ruleDescription: "Switch policies or gaits 5 times",
                isUnlocked: (t[VetbookKey.gaitChanges] ?? 0) >= 5,
                progress: progress(t[VetbookKey.gaitChanges] ?? 0, target: 5),
                progressText: String(format: "%.0f / 5", t[VetbookKey.gaitChanges] ?? 0)
            ),
            VetbookBadge(
                key: "muscle",
                glyph: "✊",
                name: "Muscle duck",
                tier: 2,
                accentHex: 0xff4b3a,
                ruleDescription: "Draw 1.2 A peak on one servo",
                isUnlocked: (hi[VetbookKey.peakCurrentA] ?? 0) >= 1.2,
                progress: progress(hi[VetbookKey.peakCurrentA] ?? 0, target: 1.2),
                progressText: String(format: "%.2f / 1.20 A", hi[VetbookKey.peakCurrentA] ?? 0)
            ),
            VetbookBadge(
                key: "battery",
                glyph: "▮",
                name: "Marathon battery",
                tier: 2,
                accentHex: 0x4ce08a,
                ruleDescription: "Stay powered 2 hours on one charge",
                isUnlocked: (hi[VetbookKey.onOneChargeS] ?? 0) >= 7200,
                progress: progress(hi[VetbookKey.onOneChargeS] ?? 0, target: 7200),
                progressText: String(format: "%.1f / 2.0 h", (hi[VetbookKey.onOneChargeS] ?? 0) / 3600.0)
            ),
            VetbookBadge(
                key: "hothead",
                glyph: "♨",
                name: "Hothead",
                tier: 1,
                accentHex: 0xff4b3a,
                ruleDescription: "CPU thermally throttled for 10 min total",
                isUnlocked: (t[VetbookKey.throttledS] ?? 0) >= 600,
                progress: progress(t[VetbookKey.throttledS] ?? 0, target: 600),
                progressText: String(format: "%.1f / 10 min", (t[VetbookKey.throttledS] ?? 0) / 60.0)
            )
        ]

        return list.sorted { lhs, rhs in
            if lhs.isUnlocked != rhs.isUnlocked {
                return lhs.isUnlocked && !rhs.isUnlocked
            }
            if lhs.tier != rhs.tier {
                return lhs.tier > rhs.tier
            }
            return lhs.progress > rhs.progress
        }
    }

    // MARK: - Fun Facts

    static func deriveFacts(_ book: Vetbook) -> [String] {
        let life = book.life
        let t = life.tallies
        let hi = life.highs
        let lo = life.lows
        let walkingHours = life.walking_s / 3600.0
        let awakeHours = life.powered_s / 3600.0

        var ranked: [(Double, String)] = []

        let d = life.distance_m
        if d >= 42_195 {
            ranked.append((9, String(format: "walked %.1f marathons", d / 42_195.0)))
        } else if d >= 400 {
            ranked.append((6, String(format: "walked %.0f laps of a running track", d / 400.0)))
        } else if d >= 50 {
            ranked.append((3, String(format: "walked %.0f swimming-pool lengths", d / 50.0)))
        }

        if walkingHours >= 0.5 && life.falls > 0 {
            let every = (walkingHours * 60.0) / Double(life.falls)
            let line = every >= 1.5
                ? String(format: "a tumble every %.0f minutes of walking", every)
                : "falls about every minute, bless it"
            ranked.append((5, line))
        }

        if life.falls >= 10 && life.soft_landings > 0 {
            let pct = 100.0 * Double(life.soft_landings) / Double(life.falls)
            ranked.append((4, String(format: "lands softly %.0f%% of the time", pct)))
        }

        if awakeHours >= 1.0 && life.pickups > 0 {
            ranked.append((4, String(format: "%.1f cuddles an hour", Double(life.pickups) / awakeHours)))
        }

        if let streak = hi[VetbookKey.walkStreakM], streak >= 20 {
            ranked.append((6, String(format: "walked %.0f m without a single fall", streak)))
        }

        if let speed = hi[VetbookKey.topSpeedMps], speed >= 0.1 {
            ranked.append((5, String(format: "top speed %.1f km/h", speed * 3.6)))
        }

        if let spin = hi[VetbookKey.spinDps], spin >= 360 {
            ranked.append((5, String(format: "once spun at %.1f turns a second", spin / 360.0)))
        }

        if let tilt = hi[VetbookKey.tiltSurvivedDeg], tilt >= 25 {
            ranked.append((6, String(format: "leaned %.0f° and did not fall", tilt)))
        }

        if let upside = t[VetbookKey.upsideDownS], upside >= 60 {
            ranked.append((4, String(format: "spent %.0f minutes upside down", upside / 60.0)))
        }

        if let photos = t[VetbookKey.photos], photos >= 10 {
            ranked.append((4, String(format: "took %.0f photos", photos)))
        }

        if let surface = t[VetbookKey.surfaceM2], surface >= 20 {
            ranked.append((5, "its laser scanned \(Int(surface.rounded()).formatted()) m² of surfaces"))
        }

        if let closest = lo[VetbookKey.closestMm], closest > 0 && closest <= 50 {
            ranked.append((3, String(format: "once put its beak %.0f mm from something", closest)))
        }

        if let flash = t[VetbookKey.flashlightS], flash >= 600 {
            ranked.append((4, String(format: "kept its flashlight on %.1f h", flash / 3600.0)))
        }

        if let flaps = t[VetbookKey.beakFlaps], flaps >= 100 {
            ranked.append((3, "flapped its beak \(Int(flaps.rounded()).formatted()) times"))
        }

        if let busiest = busiestJoint(in: book) {
            let count = Int(turns(busiest.wear).rounded())
            if count >= 100 {
                ranked.append((3, "its \(formatJointName(busiest.joint)) turned \(count.formatted()) times"))
            }
        }

        if let hardest = hardestJoint(in: book), hardest.wear.charge_as > 0 {
            ranked.append((2, "its \(formatJointName(hardest.joint)) works hardest"))
        }

        if let charge = hi[VetbookKey.onOneChargeS], charge >= 1800 {
            ranked.append((3, String(format: "ran %.1f h on one charge", charge / 3600.0)))
        }

        return ranked.sorted { $0.0 > $1.0 }.map(\.1)
    }

    // MARK: - X-Ray Metrics, Bilateral Symmetry, Master Caution, Session Diff

    static func avgCurrentMa(_ wear: VetbookWear) -> Double {
        guard wear.torqued_s > 0.001 else { return 0 }
        return max(0, (wear.charge_as / wear.torqued_s) * 1000.0)
    }

    static func workAh(_ wear: VetbookWear) -> Double {
        max(0, wear.charge_as / 3600.0)
    }

    static func turns(_ wear: VetbookWear) -> Double {
        max(0, wear.travel_rad / (2.0 * .pi))
    }

    static func totalServosReplaced(in book: Vetbook) -> Int {
        book.motors.reduce(0) { $0 + $1.retired.count }
    }

    static func totalTrips(in book: Vetbook) -> UInt64 {
        book.motors.reduce(0) { $0 &+ $1.wear.trips.total }
    }

    static func busiestJoint(in book: Vetbook) -> VetbookMotorRecord? {
        book.motors.max { $0.wear.travel_rad < $1.wear.travel_rad }
    }

    static func hardestJoint(in book: Vetbook) -> VetbookMotorRecord? {
        book.motors.max { $0.wear.charge_as < $1.wear.charge_as }
    }

    static func bilateralPairs(in book: Vetbook, mode: VetbookSymmetryMode) -> [BilateralLegPair] {
        legPairs.map { pair in
            let leftWear = book.motor(forId: pair.leftId)?.wear ?? VetbookWear()
            let rightWear = book.motor(forId: pair.rightId)?.wear ?? VetbookWear()
            let leftVal: Double
            let rightVal: Double
            let unit: String
            switch mode {
            case .swapSafeAvgMa:
                leftVal = avgCurrentMa(leftWear)
                rightVal = avgCurrentMa(rightWear)
                unit = "mA"
            case .rawWorkAh:
                leftVal = workAh(leftWear)
                rightVal = workAh(rightWear)
                unit = "Ah"
            }
            let denom = max(leftVal, rightVal, 1e-6)
            let skew = (abs(leftVal - rightVal) / denom) * 100.0
            return BilateralLegPair(
                key: pair.key,
                shortLabel: pair.shortLabel,
                fullLabel: pair.fullLabel,
                leftId: pair.leftId,
                rightId: pair.rightId,
                leftValue: leftVal,
                rightValue: rightVal,
                skewPercent: (leftVal == 0 && rightVal == 0) ? 0 : skew,
                unit: unit
            )
        }
    }

    static func masterCautionLamps(
        for book: Vetbook,
        mode: VetbookSymmetryMode = .swapSafeAvgMa,
        isSessionScope: Bool = false
    ) -> [MasterCautionLamp] {
        let tripsTotal = totalTrips(in: book)
        let worstTripMotor = book.motors.max { $0.wear.trips.total < $1.wear.trips.total }

        let totalHotSeconds = book.motors.reduce(0.0) { $0 + $1.wear.hot_s }
        let hottestMotor = book.motors.max { $0.wear.hottest_c < $1.wear.hottest_c }
        let peakMotorC = isSessionScope ? 0 : max(book.life.hottest_motor_c, hottestMotor?.wear.hottest_c ?? 0)

        let pairs = bilateralPairs(in: book, mode: mode)
        let maxSkewPair = pairs.max { $0.skewPercent < $1.skewPercent }
        let maxSkew = maxSkewPair?.skewPercent ?? 0

        let poweredHours = max(book.life.powered_s / 3600.0, 0.01)
        let busDropsPerHour = Double(book.life.bus_drops) / poweredHours

        let lowestVolts = isSessionScope ? 0 : book.life.lowest_volts
        let highestVolts = isSessionScope ? 0 : book.life.highest_volts
        let is3SPack = highestVolts > 9.5 || lowestVolts > 8.6
        let lowVoltCutoff = is3SPack ? 10.2 : 6.8

        let throttledS = book.life.tallies[VetbookKey.throttledS] ?? 0

        let thermalDetail: String = {
            if isSessionScope {
                return totalHotSeconds > 0 ? "Session hot time" : "Session delta"
            }
            return peakMotorC > 0 ? String(format: "Peak %.0f °C", peakMotorC) : "No heat read"
        }()

        return [
            MasterCautionLamp(
                id: "trip",
                title: "TRIP",
                valueText: plural(tripsTotal, singular: "trip"),
                detailText: tripsTotal > 0 && worstTripMotor != nil
                    ? "\(formatJointName(worstTripMotor!.joint)) #\(worstTripMotor!.id)"
                    : "0 faults",
                severity: tripsTotal > 0 ? .fault : .nominal,
                targetJointId: tripsTotal > 0 ? worstTripMotor?.id : nil
            ),
            MasterCautionLamp(
                id: "thermal",
                title: "THERMAL",
                valueText: String(format: "%.0fs ≥60°", totalHotSeconds),
                detailText: thermalDetail,
                severity: totalHotSeconds > 0 ? .fault : (peakMotorC >= Vetbook.hotThresholdC ? .caution : .nominal),
                targetJointId: isSessionScope ? book.motors.max { $0.wear.hot_s < $1.wear.hot_s }?.id : hottestMotor?.id
            ),
            MasterCautionLamp(
                id: "skew",
                title: "L/R SKEW",
                valueText: String(format: "%.0f%%", maxSkew),
                detailText: maxSkewPair.map { $0.fullLabel } ?? "Balanced",
                severity: maxSkew >= 28 ? .fault : (maxSkew >= 15 ? .caution : .nominal),
                targetJointId: maxSkewPair.map { $0.leftValue >= $0.rightValue ? $0.leftId : $0.rightId }
            ),
            MasterCautionLamp(
                id: "bus",
                title: "BUS / H",
                valueText: book.life.bus_drops == 0 ? "0 /h" : String(format: "%.1f /h", busDropsPerHour),
                detailText: plural(book.life.bus_drops, singular: "drop"),
                severity: busDropsPerHour >= 20 ? .fault : (busDropsPerHour >= 5 ? .caution : .nominal),
                targetJointId: nil
            ),
            MasterCautionLamp(
                id: "pack",
                title: "PACK V",
                valueText: isSessionScope ? "Lifetime" : formatPackVoltage(lowestVolts),
                detailText: isSessionScope
                    ? "Use Live HUD"
                    : (highestVolts > 0 ? String(format: "Max %.1f V", highestVolts) : "Min voltage"),
                severity: (!isSessionScope && lowestVolts > 0 && lowestVolts < lowVoltCutoff) ? .caution : .nominal,
                targetJointId: nil
            ),
            MasterCautionLamp(
                id: "cputhr",
                title: "CPU THR",
                valueText: String(format: "%.0fs", throttledS),
                detailText: (!isSessionScope && book.life.hottest_cpu_c > 0)
                    ? String(format: "CPU %.0f °C", book.life.hottest_cpu_c)
                    : "Clock ok",
                severity: throttledS >= 600 ? .fault : (throttledS > 0 ? .caution : .nominal),
                targetJointId: nil
            )
        ]
    }

    static func sessionDelta(current: Vetbook, baseline: Vetbook) -> Vetbook {
        let baseLife = baseline.life
        let curLife = current.life

        func sub(_ a: Double, _ b: Double) -> Double { max(0, a - b) }
        func subU(_ a: UInt64, _ b: UInt64) -> UInt64 { a > b ? (a - b) : 0 }

        var deltaSkills: [String: UInt64] = [:]
        for (k, v) in curLife.skills {
            let d = subU(v, baseLife.skills[k] ?? 0)
            if d > 0 { deltaSkills[k] = d }
        }

        var deltaTallies: [String: Double] = [:]
        for (k, v) in curLife.tallies {
            let d = sub(v, baseLife.tallies[k] ?? 0)
            if d > 0 { deltaTallies[k] = d }
        }

        // Lifetime extrema (`hottest_*`, `*_volts`, `highs`, `lows`) are cumulative; omit from sortie delta.
        let deltaLife = VetbookLife(
            powered_s: sub(curLife.powered_s, baseLife.powered_s),
            torqued_s: sub(curLife.torqued_s, baseLife.torqued_s),
            walking_s: sub(curLife.walking_s, baseLife.walking_s),
            standing_s: sub(curLife.standing_s, baseLife.standing_s),
            sitting_s: sub(curLife.sitting_s, baseLife.sitting_s),
            in_hands_s: sub(curLife.in_hands_s, baseLife.in_hands_s),
            fallen_s: sub(curLife.fallen_s, baseLife.fallen_s),
            theremin_s: sub(curLife.theremin_s, baseLife.theremin_s),
            singing_s: sub(curLife.singing_s, baseLife.singing_s),
            distance_m: sub(curLife.distance_m, baseLife.distance_m),
            turned_rad: sub(curLife.turned_rad, baseLife.turned_rad),
            boots: subU(curLife.boots, baseLife.boots),
            starts: subU(curLife.starts, baseLife.starts),
            updates: subU(curLife.updates, baseLife.updates),
            falls: subU(curLife.falls, baseLife.falls),
            soft_landings: subU(curLife.soft_landings, baseLife.soft_landings),
            pickups: subU(curLife.pickups, baseLife.pickups),
            ground_picks: subU(curLife.ground_picks, baseLife.ground_picks),
            sit_downs: subU(curLife.sit_downs, baseLife.sit_downs),
            stand_ups: subU(curLife.stand_ups, baseLife.stand_ups),
            wake_ups: subU(curLife.wake_ups, baseLife.wake_ups),
            pets: subU(curLife.pets, baseLife.pets),
            songs: subU(curLife.songs, baseLife.songs),
            motor_reboots: subU(curLife.motor_reboots, baseLife.motor_reboots),
            power_offs: subU(curLife.power_offs, baseLife.power_offs),
            charges: subU(curLife.charges, baseLife.charges),
            skills: deltaSkills,
            bus_drops: subU(curLife.bus_drops, baseLife.bus_drops),
            missed_ticks: subU(curLife.missed_ticks, baseLife.missed_ticks),
            hottest_motor_c: 0,
            hottest_cpu_c: 0,
            lowest_volts: 0,
            highest_volts: 0,
            tallies: deltaTallies,
            highs: [:],
            lows: [:]
        )

        let baselineById = Dictionary(baseline.motors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let canonicalCurrent = current.repaired()
        let deltaMotors: [VetbookMotorRecord] = canonicalCurrent.motors.map { curMotor in
            guard let baseMotor = baselineById[curMotor.id],
                  baseMotor.installed == curMotor.installed else {
                var fresh = curMotor
                fresh.wear.hottest_c = 0
                return fresh
            }
            let cw = curMotor.wear
            let bw = baseMotor.wear
            let wearDelta = VetbookWear(
                torqued_s: sub(cw.torqued_s, bw.torqued_s),
                travel_rad: sub(cw.travel_rad, bw.travel_rad),
                charge_as: sub(cw.charge_as, bw.charge_as),
                hottest_c: 0,
                hot_s: sub(cw.hot_s, bw.hot_s),
                trips: VetbookTrips(
                    overheat: subU(cw.trips.overheat, bw.trips.overheat),
                    encoder: subU(cw.trips.encoder, bw.trips.encoder),
                    shock: subU(cw.trips.shock, bw.trips.shock),
                    overload: subU(cw.trips.overload, bw.trips.overload)
                )
            )
            return VetbookMotorRecord(
                id: curMotor.id,
                joint: curMotor.joint,
                installed: curMotor.installed,
                wear: wearDelta,
                identity: curMotor.identity,
                retired: curMotor.retired
            )
        }

        return Vetbook(
            schema: current.schema,
            opened: current.opened,
            life: deltaLife,
            motors: deltaMotors,
            events: current.events,
            last_boot_id: current.last_boot_id,
            last_version: current.last_version,
            last_volts: current.last_volts
        )
    }

    // MARK: - Visible Sensor Record Cartridges (Excludes since_charge_s & laser_m2)

    static func visibleRecords(from book: Vetbook) -> [VetbookRecordCartridge] {
        let t = book.life.tallies.filter { !VetbookKey.hiddenInternalKeys.contains($0.key) }
        let hi = book.life.highs.filter { !VetbookKey.hiddenInternalKeys.contains($0.key) }
        let lo = book.life.lows.filter { !VetbookKey.hiddenInternalKeys.contains($0.key) }

        var cards: [VetbookRecordCartridge] = []

        if let v = hi[VetbookKey.topSpeedMps], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.topSpeedMps,
                title: "TOP SPEED",
                valueText: String(format: "%.2f m/s", v),
                detailText: String(format: "%.1f km/h peak", v * 3.6),
                accentHex: 0x2ff0e6
            ))
        }
        if let v = hi[VetbookKey.walkStreakM], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.walkStreakM,
                title: "WALK STREAK",
                valueText: formatDistance(v),
                detailText: "Without falling",
                accentHex: 0x4ce08a
            ))
        }
        if let v = hi[VetbookKey.tiltSurvivedDeg], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.tiltSurvivedDeg,
                title: "TILT SURVIVED",
                valueText: String(format: "%.0f°", v),
                detailText: "Recovered upright",
                accentHex: 0xffd23f
            ))
        }
        if let v = hi[VetbookKey.spinDps], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.spinDps,
                title: "FASTEST SPIN",
                valueText: String(format: "%.0f °/s", v),
                detailText: String(format: "%.1f turns/s", v / 360.0),
                accentHex: 0x2ff0e6
            ))
        }
        if let v = hi[VetbookKey.peakCurrentA], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.peakCurrentA,
                title: "PEAK SERVO",
                valueText: String(format: "%.2f A", v),
                detailText: "Single-joint spike",
                accentHex: 0xff7a2f
            ))
        }
        if let v = hi[VetbookKey.jointSpeedDps], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.jointSpeedDps,
                title: "JOINT SPEED",
                valueText: String(format: "%.0f °/s", v),
                detailText: "Fastest servo sweep",
                accentHex: 0xff7a2f
            ))
        }
        if let v = hi[VetbookKey.onOneChargeS], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.onOneChargeS,
                title: "ONE CHARGE",
                valueText: formatDuration(v),
                detailText: "Longest run",
                accentHex: 0x4ce08a
            ))
        }
        if let v = lo[VetbookKey.closestMm], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.closestMm,
                title: "CLOSEST SIGHT",
                valueText: formatClosestMm(v),
                detailText: "Nearest ToF target",
                accentHex: 0xff2fa8
            ))
        }
        if let v = hi[VetbookKey.farthestMm], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.farthestMm,
                title: "FARTHEST SIGHT",
                valueText: formatClosestMm(v),
                detailText: "Farthest ToF lock",
                accentHex: 0x2ff0e6
            ))
        }
        if let v = t[VetbookKey.surfaceM2], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.surfaceM2,
                title: "SURFACE MAPPED",
                valueText: String(format: "%.0f m²", v),
                detailText: "ToF depth novelty",
                accentHex: 0x4ce08a
            ))
        }
        if let v = t[VetbookKey.photos], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.photos,
                title: "PHOTOS",
                valueText: "\(Int(v.rounded()).formatted())",
                detailText: "Frame snapshots",
                accentHex: 0xff2fa8
            ))
        }
        if let v = t[VetbookKey.sounds], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.sounds,
                title: "QUACKS & CHIRPS",
                valueText: "\(Int(v.rounded()).formatted())",
                detailText: "Voice clips played",
                accentHex: 0xffd23f
            ))
        }
        if let v = t[VetbookKey.beakFlaps], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.beakFlaps,
                title: "BEAK FLAPS",
                valueText: "\(Int(v.rounded()).formatted())",
                detailText: "Open past 50%",
                accentHex: 0xff7a2f
            ))
        }
        if let v = t[VetbookKey.flashlightS], v > 0 {
            cards.append(VetbookRecordCartridge(
                id: VetbookKey.flashlightS,
                title: "FLASHLIGHT",
                valueText: formatDuration(v),
                detailText: "\(Int((t[VetbookKey.flashlightOn] ?? 0).rounded())) toggles",
                accentHex: 0xffd23f
            ))
        }

        return cards
    }

    // MARK: - Formatting Helpers

    static func formatDate(_ unixSeconds: UInt64) -> String {
        guard unixSeconds >= Vetbook.validNtpTimestampFloor else {
            return "Date unset"
        }
        let date = Date(timeIntervalSince1970: TimeInterval(unixSeconds))
        return dateFormatter.string(from: date)
    }

    static func formatShortDate(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    static func formatDuration(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        if clamped < 60 {
            return String(format: "%.0fs", clamped)
        }
        if clamped < 3600 {
            let m = Int(clamped / 60)
            let s = Int(clamped.truncatingRemainder(dividingBy: 60))
            return s > 0 ? "\(m)m \(s)s" : "\(m)m"
        }
        return String(format: "%.1f h", clamped / 3600.0)
    }

    static func formatDistance(_ meters: Double) -> String {
        let clamped = max(0, meters)
        if clamped >= 1000 {
            return String(format: "%.2f km", clamped / 1000.0)
        }
        return String(format: "%.0f m", clamped)
    }

    static func formatPackVoltage(_ volts: Double) -> String {
        guard volts > 0, volts.isFinite else { return "—" }
        return String(format: "%.2f V", volts)
    }

    static func formatClosestMm(_ mm: Double) -> String {
        guard mm > 0, mm.isFinite else { return "—" }
        if mm >= 1000 {
            return String(format: "%.2f m", mm / 1000.0)
        }
        if mm >= 100 {
            return String(format: "%.1f cm", mm / 10.0)
        }
        return String(format: "%.0f mm", mm)
    }

    static func plural(_ count: Int, singular: String, plural: String? = nil) -> String {
        let word = (count == 1) ? singular : (plural ?? "\(singular)s")
        return "\(count) \(word)"
    }

    static func plural(_ count: UInt64, singular: String, plural: String? = nil) -> String {
        let word = (count == 1) ? singular : (plural ?? "\(singular)s")
        return "\(count) \(word)"
    }

    static func formatJointName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private static let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .none
        return fmt
    }()
}
