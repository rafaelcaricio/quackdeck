import Foundation

enum VetbookKey {
    // robotd tallies
    static let upsideDownS = "upside_down_s"
    static let flashlightS = "flashlight_s"
    static let flashlightOn = "flashlight_on"
    static let sounds = "sounds"
    static let beakFlaps = "beak_flaps"
    static let gaitChanges = "gait_changes"
    static let throttledS = "throttled_s"
    static let sinceChargeS = "since_charge_s"

    // robotd highs
    static let spinDps = "spin_dps"
    static let topSpeedMps = "top_speed_mps"
    static let walkStreakM = "walk_streak_m"
    static let tiltSurvivedDeg = "tilt_survived_deg"
    static let peakCurrentA = "peak_current_a"
    static let jointSpeedDps = "joint_speed_dps"
    static let onOneChargeS = "on_one_charge_s"

    // mediad tallies
    static let photos = "photos"
    static let videoS = "video_s"
    static let remoteVisits = "remote_visits"

    // tofd tallies & bounds
    static let surfaceM2 = "surface_m2"
    static let tofFrames = "tof_frames"
    static let closestMm = "closest_mm"
    static let farthestMm = "farthest_mm"

    // Internal/legacy bookkeeping keys that must not be displayed as user-facing records
    static let hiddenInternalKeys: Set<String> = [sinceChargeS, "laser_m2"]
}

struct Vetbook: Codable, Sendable, Equatable {
    static let currentSchema: UInt32 = 1
    static let maxEvents: Int = 300
    // Upstream `duck_ipc_proto::vetbook::HOT_C` is 60.0 °C (`hot_s` counter threshold).
    static let hotThresholdC: Double = 60.0
    static let highHeatReferenceC: Double = 70.0
    static let warmThresholdC: Double = 52.0
    static let validNtpTimestampFloor: UInt64 = 1_600_000_000

    var schema: UInt32
    var opened: UInt64
    var life: VetbookLife
    var motors: [VetbookMotorRecord]
    var events: [VetbookEvent]
    var last_boot_id: String
    var last_version: String
    var last_volts: Double

    enum CodingKeys: String, CodingKey {
        case schema
        case opened
        case life
        case motors
        case events
        case last_boot_id
        case last_version
        case last_volts
    }

    init(
        schema: UInt32 = Self.currentSchema,
        opened: UInt64 = 0,
        life: VetbookLife = VetbookLife(),
        motors: [VetbookMotorRecord] = [],
        events: [VetbookEvent] = [],
        last_boot_id: String = "",
        last_version: String = "",
        last_volts: Double = 0
    ) {
        self.schema = schema
        self.opened = opened
        self.life = life
        self.motors = motors
        self.events = events
        self.last_boot_id = last_boot_id
        self.last_version = last_version
        self.last_volts = last_volts.isFinite ? last_volts : 0
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decodeIfPresent(UInt32.self, forKey: .schema) ?? Self.currentSchema
        opened = try container.decodeIfPresent(UInt64.self, forKey: .opened) ?? 0
        life = try container.decodeIfPresent(VetbookLife.self, forKey: .life) ?? VetbookLife()
        motors = try container.decodeIfPresent([VetbookMotorRecord].self, forKey: .motors) ?? []
        events = try container.decodeIfPresent([VetbookEvent].self, forKey: .events) ?? []
        last_boot_id = try container.decodeIfPresent(String.self, forKey: .last_boot_id) ?? ""
        last_version = try container.decodeIfPresent(String.self, forKey: .last_version) ?? ""
        let rawVolts = try container.decodeIfPresent(Double.self, forKey: .last_volts) ?? 0
        last_volts = rawVolts.isFinite ? rawVolts : 0
    }

    /// Ensures every canonical Microduck joint has a unique record while deduplicating any repeated IDs.
    func repaired() -> Vetbook {
        var copy = self
        var seenIds = Set<UInt8>()
        var byId: [UInt8: VetbookMotorRecord] = [:]
        var extras: [VetbookMotorRecord] = []
        let canonicalSet = Set(MicroduckJoints.defaultIds)

        for motor in motors {
            guard seenIds.insert(motor.id).inserted else {
                continue
            }
            if canonicalSet.contains(motor.id) {
                byId[motor.id] = motor
            } else {
                extras.append(motor)
            }
        }

        var ordered: [VetbookMotorRecord] = []
        ordered.reserveCapacity(MicroduckJoints.defaultIds.count + extras.count)

        for (id, jointName) in zip(MicroduckJoints.defaultIds, MicroduckJoints.defaultNames) {
            if var existing = byId[id] {
                if existing.joint.isEmpty {
                    existing.joint = jointName
                }
                ordered.append(existing)
            } else {
                ordered.append(
                    VetbookMotorRecord(
                        id: id,
                        joint: jointName,
                        installed: opened
                    )
                )
            }
        }
        ordered.append(contentsOf: extras)
        copy.motors = ordered
        copy.schema = Self.currentSchema
        return copy
    }

    func motor(forId id: UInt8) -> VetbookMotorRecord? {
        motors.first { $0.id == id }
    }

    func motor(forJointName name: String) -> VetbookMotorRecord? {
        motors.first { $0.joint == name }
    }

    /// Returns true only when `after` contains at least one newly appended `note` event matching `text`.
    static func hasNewMatchingNote(before: [VetbookEvent], after: [VetbookEvent], text: String) -> Bool {
        if after.count > before.count {
            return after.dropFirst(before.count).contains { $0.kind == "note" && $0.text == text }
        }
        if before.count == Self.maxEvents, after.count == Self.maxEvents {
            for k in stride(from: after.count, through: 0, by: -1) {
                if before.suffix(k).elementsEqual(after.prefix(k)) {
                    return after.dropFirst(k).contains { $0.kind == "note" && $0.text == text }
                }
            }
        }
        return false
    }
}

struct VetbookLife: Codable, Sendable, Equatable {
    var powered_s: Double
    var torqued_s: Double
    var walking_s: Double
    var standing_s: Double
    var sitting_s: Double
    var in_hands_s: Double
    var fallen_s: Double
    var theremin_s: Double
    var singing_s: Double

    var distance_m: Double
    var turned_rad: Double

    var boots: UInt64
    var starts: UInt64
    var updates: UInt64
    var falls: UInt64
    var soft_landings: UInt64
    var pickups: UInt64
    var ground_picks: UInt64
    var sit_downs: UInt64
    var stand_ups: UInt64
    var wake_ups: UInt64
    var pets: UInt64
    var songs: UInt64
    var motor_reboots: UInt64
    var power_offs: UInt64
    var charges: UInt64
    var skills: [String: UInt64]

    var bus_drops: UInt64
    var missed_ticks: UInt64

    var hottest_motor_c: Double
    var hottest_cpu_c: Double
    var lowest_volts: Double
    var highest_volts: Double

    var tallies: [String: Double]
    var highs: [String: Double]
    var lows: [String: Double]

    enum CodingKeys: String, CodingKey {
        case powered_s, torqued_s, walking_s, standing_s, sitting_s
        case in_hands_s, fallen_s, theremin_s, singing_s
        case distance_m, turned_rad
        case boots, starts, updates, falls, soft_landings, pickups
        case ground_picks, sit_downs, stand_ups, wake_ups, pets, songs
        case motor_reboots, power_offs, charges, skills
        case bus_drops, missed_ticks
        case hottest_motor_c, hottest_cpu_c, lowest_volts, highest_volts
        case tallies, highs, lows
    }

    init(
        powered_s: Double = 0,
        torqued_s: Double = 0,
        walking_s: Double = 0,
        standing_s: Double = 0,
        sitting_s: Double = 0,
        in_hands_s: Double = 0,
        fallen_s: Double = 0,
        theremin_s: Double = 0,
        singing_s: Double = 0,
        distance_m: Double = 0,
        turned_rad: Double = 0,
        boots: UInt64 = 0,
        starts: UInt64 = 0,
        updates: UInt64 = 0,
        falls: UInt64 = 0,
        soft_landings: UInt64 = 0,
        pickups: UInt64 = 0,
        ground_picks: UInt64 = 0,
        sit_downs: UInt64 = 0,
        stand_ups: UInt64 = 0,
        wake_ups: UInt64 = 0,
        pets: UInt64 = 0,
        songs: UInt64 = 0,
        motor_reboots: UInt64 = 0,
        power_offs: UInt64 = 0,
        charges: UInt64 = 0,
        skills: [String: UInt64] = [:],
        bus_drops: UInt64 = 0,
        missed_ticks: UInt64 = 0,
        hottest_motor_c: Double = 0,
        hottest_cpu_c: Double = 0,
        lowest_volts: Double = 0,
        highest_volts: Double = 0,
        tallies: [String: Double] = [:],
        highs: [String: Double] = [:],
        lows: [String: Double] = [:]
    ) {
        self.powered_s = Self.finite(powered_s)
        self.torqued_s = Self.finite(torqued_s)
        self.walking_s = Self.finite(walking_s)
        self.standing_s = Self.finite(standing_s)
        self.sitting_s = Self.finite(sitting_s)
        self.in_hands_s = Self.finite(in_hands_s)
        self.fallen_s = Self.finite(fallen_s)
        self.theremin_s = Self.finite(theremin_s)
        self.singing_s = Self.finite(singing_s)
        self.distance_m = Self.finite(distance_m)
        self.turned_rad = Self.finite(turned_rad)
        self.boots = boots
        self.starts = starts
        self.updates = updates
        self.falls = falls
        self.soft_landings = soft_landings
        self.pickups = pickups
        self.ground_picks = ground_picks
        self.sit_downs = sit_downs
        self.stand_ups = stand_ups
        self.wake_ups = wake_ups
        self.pets = pets
        self.songs = songs
        self.motor_reboots = motor_reboots
        self.power_offs = power_offs
        self.charges = charges
        self.skills = skills
        self.bus_drops = bus_drops
        self.missed_ticks = missed_ticks
        self.hottest_motor_c = Self.finite(hottest_motor_c)
        self.hottest_cpu_c = Self.finite(hottest_cpu_c)
        self.lowest_volts = Self.finite(lowest_volts)
        self.highest_volts = Self.finite(highest_volts)
        self.tallies = Self.sanitizeMap(tallies)
        self.highs = Self.sanitizeMap(highs)
        self.lows = Self.sanitizeMap(lows)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        powered_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .powered_s) ?? 0)
        torqued_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .torqued_s) ?? 0)
        walking_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .walking_s) ?? 0)
        standing_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .standing_s) ?? 0)
        sitting_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .sitting_s) ?? 0)
        in_hands_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .in_hands_s) ?? 0)
        fallen_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .fallen_s) ?? 0)
        theremin_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .theremin_s) ?? 0)
        singing_s = Self.finite(try c.decodeIfPresent(Double.self, forKey: .singing_s) ?? 0)
        distance_m = Self.finite(try c.decodeIfPresent(Double.self, forKey: .distance_m) ?? 0)
        turned_rad = Self.finite(try c.decodeIfPresent(Double.self, forKey: .turned_rad) ?? 0)
        boots = try c.decodeIfPresent(UInt64.self, forKey: .boots) ?? 0
        starts = try c.decodeIfPresent(UInt64.self, forKey: .starts) ?? 0
        updates = try c.decodeIfPresent(UInt64.self, forKey: .updates) ?? 0
        falls = try c.decodeIfPresent(UInt64.self, forKey: .falls) ?? 0
        soft_landings = try c.decodeIfPresent(UInt64.self, forKey: .soft_landings) ?? 0
        pickups = try c.decodeIfPresent(UInt64.self, forKey: .pickups) ?? 0
        ground_picks = try c.decodeIfPresent(UInt64.self, forKey: .ground_picks) ?? 0
        sit_downs = try c.decodeIfPresent(UInt64.self, forKey: .sit_downs) ?? 0
        stand_ups = try c.decodeIfPresent(UInt64.self, forKey: .stand_ups) ?? 0
        wake_ups = try c.decodeIfPresent(UInt64.self, forKey: .wake_ups) ?? 0
        pets = try c.decodeIfPresent(UInt64.self, forKey: .pets) ?? 0
        songs = try c.decodeIfPresent(UInt64.self, forKey: .songs) ?? 0
        motor_reboots = try c.decodeIfPresent(UInt64.self, forKey: .motor_reboots) ?? 0
        power_offs = try c.decodeIfPresent(UInt64.self, forKey: .power_offs) ?? 0
        charges = try c.decodeIfPresent(UInt64.self, forKey: .charges) ?? 0
        skills = try c.decodeIfPresent([String: UInt64].self, forKey: .skills) ?? [:]
        bus_drops = try c.decodeIfPresent(UInt64.self, forKey: .bus_drops) ?? 0
        missed_ticks = try c.decodeIfPresent(UInt64.self, forKey: .missed_ticks) ?? 0
        hottest_motor_c = Self.finite(try c.decodeIfPresent(Double.self, forKey: .hottest_motor_c) ?? 0)
        hottest_cpu_c = Self.finite(try c.decodeIfPresent(Double.self, forKey: .hottest_cpu_c) ?? 0)
        lowest_volts = Self.finite(try c.decodeIfPresent(Double.self, forKey: .lowest_volts) ?? 0)
        highest_volts = Self.finite(try c.decodeIfPresent(Double.self, forKey: .highest_volts) ?? 0)
        tallies = Self.sanitizeMap(try c.decodeIfPresent([String: Double].self, forKey: .tallies) ?? [:])
        highs = Self.sanitizeMap(try c.decodeIfPresent([String: Double].self, forKey: .highs) ?? [:])
        lows = Self.sanitizeMap(try c.decodeIfPresent([String: Double].self, forKey: .lows) ?? [:])
    }

    private static func finite(_ v: Double) -> Double {
        v.isFinite ? v : 0
    }

    private static func sanitizeMap(_ raw: [String: Double]) -> [String: Double] {
        var clean: [String: Double] = [:]
        for (k, v) in raw where v.isFinite {
            clean[k] = v
        }
        return clean
    }
}

struct VetbookMotorRecord: Codable, Sendable, Equatable, Identifiable {
    var id: UInt8
    var joint: String
    var installed: UInt64
    var wear: VetbookWear
    var identity: VetbookMotorIdentity?
    var retired: [VetbookRetiredServo]

    enum CodingKeys: String, CodingKey {
        case id, joint, installed, wear, identity, retired
    }

    init(
        id: UInt8 = 0,
        joint: String = "",
        installed: UInt64 = 0,
        wear: VetbookWear = VetbookWear(),
        identity: VetbookMotorIdentity? = nil,
        retired: [VetbookRetiredServo] = []
    ) {
        self.id = id
        self.joint = joint
        self.installed = installed
        self.wear = wear
        self.identity = identity
        self.retired = retired
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UInt8.self, forKey: .id) ?? 0
        joint = try c.decodeIfPresent(String.self, forKey: .joint) ?? ""
        installed = try c.decodeIfPresent(UInt64.self, forKey: .installed) ?? 0
        wear = try c.decodeIfPresent(VetbookWear.self, forKey: .wear) ?? VetbookWear()
        identity = try c.decodeIfPresent(VetbookMotorIdentity.self, forKey: .identity)
        retired = try c.decodeIfPresent([VetbookRetiredServo].self, forKey: .retired) ?? []
    }
}

struct VetbookWear: Codable, Sendable, Equatable {
    var torqued_s: Double
    var travel_rad: Double
    var charge_as: Double
    var hottest_c: Double
    var hot_s: Double
    var trips: VetbookTrips

    enum CodingKeys: String, CodingKey {
        case torqued_s, travel_rad, charge_as, hottest_c, hot_s, trips
    }

    init(
        torqued_s: Double = 0,
        travel_rad: Double = 0,
        charge_as: Double = 0,
        hottest_c: Double = 0,
        hot_s: Double = 0,
        trips: VetbookTrips = VetbookTrips()
    ) {
        self.torqued_s = torqued_s.isFinite ? torqued_s : 0
        self.travel_rad = travel_rad.isFinite ? travel_rad : 0
        self.charge_as = charge_as.isFinite ? charge_as : 0
        self.hottest_c = hottest_c.isFinite ? hottest_c : 0
        self.hot_s = hot_s.isFinite ? hot_s : 0
        self.trips = trips
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let ts = try c.decodeIfPresent(Double.self, forKey: .torqued_s) ?? 0
        let tr = try c.decodeIfPresent(Double.self, forKey: .travel_rad) ?? 0
        let ca = try c.decodeIfPresent(Double.self, forKey: .charge_as) ?? 0
        let hc = try c.decodeIfPresent(Double.self, forKey: .hottest_c) ?? 0
        let hs = try c.decodeIfPresent(Double.self, forKey: .hot_s) ?? 0
        torqued_s = ts.isFinite ? ts : 0
        travel_rad = tr.isFinite ? tr : 0
        charge_as = ca.isFinite ? ca : 0
        hottest_c = hc.isFinite ? hc : 0
        hot_s = hs.isFinite ? hs : 0
        trips = try c.decodeIfPresent(VetbookTrips.self, forKey: .trips) ?? VetbookTrips()
    }
}

struct VetbookTrips: Codable, Sendable, Equatable {
    // Bit 0 (voltage) is intentionally omitted in upstream protocol and ignored on decode.
    var overheat: UInt64
    var encoder: UInt64
    var shock: UInt64
    var overload: UInt64

    var total: UInt64 {
        overheat &+ encoder &+ shock &+ overload
    }

    enum CodingKeys: String, CodingKey {
        case overheat, encoder, shock, overload
    }

    init(overheat: UInt64 = 0, encoder: UInt64 = 0, shock: UInt64 = 0, overload: UInt64 = 0) {
        self.overheat = overheat
        self.encoder = encoder
        self.shock = shock
        self.overload = overload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        overheat = try c.decodeIfPresent(UInt64.self, forKey: .overheat) ?? 0
        encoder = try c.decodeIfPresent(UInt64.self, forKey: .encoder) ?? 0
        shock = try c.decodeIfPresent(UInt64.self, forKey: .shock) ?? 0
        overload = try c.decodeIfPresent(UInt64.self, forKey: .overload) ?? 0
    }
}

struct VetbookRetiredServo: Codable, Sendable, Equatable, Identifiable {
    var id: String { "\(installed)-\(removed)" }
    var installed: UInt64
    var removed: UInt64
    var wear: VetbookWear
    var identity: VetbookMotorIdentity?

    enum CodingKeys: String, CodingKey {
        case installed, removed, wear, identity
    }

    init(
        installed: UInt64 = 0,
        removed: UInt64 = 0,
        wear: VetbookWear = VetbookWear(),
        identity: VetbookMotorIdentity? = nil
    ) {
        self.installed = installed
        self.removed = removed
        self.wear = wear
        self.identity = identity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        installed = try c.decodeIfPresent(UInt64.self, forKey: .installed) ?? 0
        removed = try c.decodeIfPresent(UInt64.self, forKey: .removed) ?? 0
        wear = try c.decodeIfPresent(VetbookWear.self, forKey: .wear) ?? VetbookWear()
        identity = try c.decodeIfPresent(VetbookMotorIdentity.self, forKey: .identity)
    }
}

struct VetbookMotorIdentity: Codable, Sendable, Equatable {
    var model: UInt16
    var firmware: UInt8

    enum CodingKeys: String, CodingKey {
        case model, firmware
    }

    init(model: UInt16 = 0, firmware: UInt8 = 0) {
        self.model = model
        self.firmware = firmware
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = try c.decodeIfPresent(UInt16.self, forKey: .model) ?? 0
        firmware = try c.decodeIfPresent(UInt8.self, forKey: .firmware) ?? 0
    }
}

struct VetbookEvent: Codable, Sendable, Equatable {
    var at: UInt64
    var kind: String
    var text: String

    enum CodingKeys: String, CodingKey {
        case at, kind, text
    }

    init(at: UInt64 = 0, kind: String = "", text: String = "") {
        self.at = at
        self.kind = kind
        self.text = text
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = try c.decodeIfPresent(UInt64.self, forKey: .at) ?? 0
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
    }
}

// MARK: - account.* & vetbook.share (optional updaterd RPCs)

struct AccountInfo: Codable, Sendable, Equatable {
    let username: String
    let token_expires_in: Int64
    let refreshable: Bool

    enum CodingKeys: String, CodingKey {
        case username, token_expires_in, refreshable
    }

    init(username: String = "", token_expires_in: Int64 = 0, refreshable: Bool = false) {
        self.username = username
        self.token_expires_in = token_expires_in
        self.refreshable = refreshable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        token_expires_in = try c.decodeIfPresent(Int64.self, forKey: .token_expires_in) ?? 0
        refreshable = try c.decodeIfPresent(Bool.self, forKey: .refreshable) ?? false
    }
}

struct AccountLoginResult: Codable, Sendable, Equatable {
    let user_code: String
    let verification_uri: String
    let verification_uri_complete: String
    let expires_in: UInt64
    let interval: UInt64

    enum CodingKeys: String, CodingKey {
        case user_code, verification_uri, verification_uri_complete, expires_in, interval
    }

    init(
        user_code: String = "",
        verification_uri: String = "",
        verification_uri_complete: String = "",
        expires_in: UInt64 = 0,
        interval: UInt64 = 0
    ) {
        self.user_code = user_code
        self.verification_uri = verification_uri
        self.verification_uri_complete = verification_uri_complete
        self.expires_in = expires_in
        self.interval = interval
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        user_code = try c.decodeIfPresent(String.self, forKey: .user_code) ?? ""
        verification_uri = try c.decodeIfPresent(String.self, forKey: .verification_uri) ?? ""
        verification_uri_complete = try c.decodeIfPresent(String.self, forKey: .verification_uri_complete) ?? ""
        expires_in = try c.decodeIfPresent(UInt64.self, forKey: .expires_in) ?? 0
        interval = try c.decodeIfPresent(UInt64.self, forKey: .interval) ?? 0
    }
}

struct AccountStatusResult: Codable, Sendable, Equatable {
    let account: AccountInfo?
    let login: AccountLoginResult?
    let last_error: String?
}

struct VetbookShareResult: Codable, Sendable, Equatable {
    let url: String
    let image: String
    let dataset: String
    let card: String
    let listed: Bool

    enum CodingKeys: String, CodingKey {
        case url, image, dataset, card, listed
    }

    init(url: String = "", image: String = "", dataset: String = "", card: String = "", listed: Bool = false) {
        self.url = url
        self.image = image
        self.dataset = dataset
        self.card = card
        self.listed = listed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        image = try c.decodeIfPresent(String.self, forKey: .image) ?? ""
        dataset = try c.decodeIfPresent(String.self, forKey: .dataset) ?? ""
        card = try c.decodeIfPresent(String.self, forKey: .card) ?? ""
        listed = try c.decodeIfPresent(Bool.self, forKey: .listed) ?? false
    }
}

// MARK: - Local Cache & Pending Notes

struct PendingVetbookNote: Codable, Sendable, Equatable, Identifiable {
    let id: UUID
    let text: String
    let createdAt: Date
    var deliveryUncertain: Bool

    enum CodingKeys: String, CodingKey {
        case id, text, createdAt, deliveryUncertain
    }

    init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date = Date(),
        deliveryUncertain: Bool = false
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.deliveryUncertain = deliveryUncertain
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        deliveryUncertain = try c.decodeIfPresent(Bool.self, forKey: .deliveryUncertain) ?? false
    }
}

struct CachedVetbook: Codable, Sendable, Equatable {
    let robotId: String
    var duckName: String
    var book: Vetbook
    var fetchedAt: Date
    var pendingNotes: [PendingVetbookNote]

    init(
        robotId: String,
        duckName: String,
        book: Vetbook,
        fetchedAt: Date = Date(),
        pendingNotes: [PendingVetbookNote] = []
    ) {
        self.robotId = robotId
        self.duckName = duckName
        self.book = book
        self.fetchedAt = fetchedAt
        self.pendingNotes = pendingNotes
    }
}
