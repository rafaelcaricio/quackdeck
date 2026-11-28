import Foundation
import Observation
import SwiftUI

enum ThermalAlertLevel: Equatable, Sendable {
    case normal
    case warm
    case hot
}

enum VetbookSubtab: String, CaseIterable, Hashable {
    case xray
    case life
    case trophies
    case log

    var title: String {
        switch self {
        case .xray: return "X-RAY"
        case .life: return "LIFE"
        case .trophies: return "TROPHIES"
        case .log: return "LOG"
        }
    }
}

struct VetbookDuckOption: Identifiable, Equatable {
    let robotId: String
    let name: String
    let isActive: Bool
    var id: String { robotId }
}

struct ActiveVetbookContext: Equatable {
    let robotId: String?
    let duckName: String
    let book: Vetbook?
    let fetchedAt: Date?
    let isLive: Bool
    let isDemo: Bool
    let isUnsupported: Bool
    let pendingNotes: [PendingVetbookNote]
    let sessionBaseline: Vetbook?
    let sessionStartedAt: Date?
}

enum VetbookNoteOutcome: Equatable, Sendable {
    case sent(String)
    case queuedOffline(String)
    case uncertain(String)
    case refused(String)
    case failed(String)

    var message: String {
        switch self {
        case .sent(let msg),
             .queuedOffline(let msg),
             .uncertain(let msg),
             .refused(let msg),
             .failed(let msg):
            return msg
        }
    }

    var shouldClearDraft: Bool {
        switch self {
        case .sent, .queuedOffline: return true
        case .uncertain, .refused, .failed: return false
        }
    }

    var isPositive: Bool {
        switch self {
        case .sent, .queuedOffline: return true
        case .uncertain, .refused, .failed: return false
        }
    }
}

private struct VetbookSessionBaselineEntry: Equatable {
    let sessionIdentity: ObjectIdentifier
    let book: Vetbook
    let startedAt: Date
}

struct RemovedPendingVetbookNote: Equatable {
    let robotId: String
    let duckName: String
    let note: PendingVetbookNote
    let index: Int
}

struct BoundCockpitConfirmation: Equatable {
    let id: UUID
    let sessionGeneration: UInt64
    let robotId: String?
    let confirmation: CockpitConfirmation
}

@MainActor
@Observable
final class AppState {
    static let defaultTofOverlayOpacity: Double = 0.45
    static let tofOverlayOpacityRange: ClosedRange<Double> = 0.05...1.0

    private static let tofOverlayEnabledKey = "com.caricio.quackdeck.tofOverlayEnabled"
    private static let tofOverlayOpacityKey = "com.caricio.quackdeck.tofOverlayOpacity"

    let bleManager = BleManager()
    private let vault: RobotVault
    private let vetbookCacheStore: VetbookCacheStore
    @ObservationIgnored private let defaults: UserDefaults

    private(set) var pairedDucks: [PairedDuck] = []
    private(set) var lastConnectedDuck: PairedDuck?
    private(set) var isRetryingConnection: Bool = false
    private(set) var connectingRobotId: String?
    private var liveSession: LiveRobotSession?
    private var demoSession: DemoRobotSession?
    private(set) var demoPreferences = DuckPreferences()

    var isDucksSheetPresented: Bool = false
    var activeAlertMessage: String?

    // Vet Book state & offline cache
    var selectedVetbookRobotId: String?
    var selectedVetbookSubtab: VetbookSubtab = .xray
    var selectedXRayJointId: UInt8 = 23
    var vetbookNoteDraftsByRobotId: [String: String] = [:]
    var isLandscapeVetbookPresented: Bool = false
    var pendingPortraitTabRequest: PortraitTab?
    var pendingOpenDucksAfterVetbookDismiss: Bool = false
    private(set) var cachedVetbooksByRobotId: [String: CachedVetbook] = [:]
    private var vetbookSessionBaselineByRobotId: [String: VetbookSessionBaselineEntry] = [:]
    private(set) var isRefreshingVetbook: Bool = false
    private(set) var isFlushingVetbookNotes: Bool = false
    private(set) var sendingPendingNoteId: UUID? = nil
    private(set) var lastRemovedPendingNote: RemovedPendingVetbookNote? = nil
    private(set) var pendingNotesSyncError: String?
    @ObservationIgnored private var vetbookVisible: Bool = false
    @ObservationIgnored private var flushFailureCountByRobotId: [String: Int] = [:]
    @ObservationIgnored private var nextFlushAllowedAtByRobotId: [String: Date] = [:]
    @ObservationIgnored private var isFlushHaltedRefusalByRobotId: [String: Bool] = [:]

    var isTofOverlayEnabled: Bool {
        didSet {
            defaults.set(isTofOverlayEnabled, forKey: Self.tofOverlayEnabledKey)
        }
    }

    var tofOverlayOpacity: Double {
        didSet {
            let clamped = Self.clampTofOverlayOpacity(tofOverlayOpacity)
            if clamped != tofOverlayOpacity {
                tofOverlayOpacity = clamped
                return
            }
            defaults.set(clamped, forKey: Self.tofOverlayOpacityKey)
        }
    }

    // Cockpit state machine latches, guards, and active confirmation
    private(set) var awaitingPostHomingPolicies: Bool = false
    private(set) var isSitSettling: Bool = false
    private(set) var isAutoRising: Bool = false
    private(set) var isRestingPending: Bool = false
    private(set) var isShutdownPending: Bool = false
    private(set) var disarmedWhileFallen: Bool = false
    private(set) var inFlightAction: CockpitAction?
    private(set) var slotGuardActive: Bool = false
    private(set) var didConfirmSitThisSession: Bool = false
    private(set) var activeEmotionName: String?
    private(set) var activeEmotionEndsAt: Date?
    private(set) var activeEmotionDurationKnown: Bool = false
    private(set) var emotionStatusNote: String?
    private(set) var activeKickReservationSide: KickSide?
    private(set) var pendingBoundConfirmation: BoundCockpitConfirmation?
    var pendingConfirmation: CockpitConfirmation? {
        get { pendingBoundConfirmation?.confirmation }
        set {
            if let newValue {
                pendingBoundConfirmation = BoundCockpitConfirmation(
                    id: UUID(),
                    sessionGeneration: sessionSelectionGeneration,
                    robotId: currentRobotId,
                    confirmation: newValue
                )
            } else {
                pendingBoundConfirmation = nil
            }
        }
    }

    // Continuous drive state kept at app level for instant scenePhase & navigation zeroing
    private(set) var stickForward: Double = 0
    private(set) var stickTurnLeft: Double = 0
    private(set) var strafeLeft: Double = 0
    private(set) var turnYawLeft: Double = 0
    private(set) var inputResetGeneration: UInt64 = 0

    var combinedYawNormalized: Double {
        max(-1, min(1, stickTurnLeft + turnYawLeft))
    }

    var hasActiveDriveInput: Bool {
        stickForward != 0 || stickTurnLeft != 0 || strafeLeft != 0 || turnYawLeft != 0
    }

    // Internal transition & timer tracking
    @ObservationIgnored private var lastObservedPolicy: String?
    @ObservationIgnored private var lastResolvedCockpitState: CockpitState = .offline
    @ObservationIgnored private var lastResolvedLayoutCockpitState: CockpitState = .offline
    @ObservationIgnored private var inFlightStartState: CockpitState?
    @ObservationIgnored private var autoRiseSawDrivingPolicy: Bool = false
    @ObservationIgnored private var suppressNextPostHomingLatch: Bool = false
    @ObservationIgnored private var postHomingTask: Task<Void, Never>?
    @ObservationIgnored private var sitSettleTask: Task<Void, Never>?
    @ObservationIgnored private var autoRiseTask: Task<Void, Never>?
    @ObservationIgnored private var restPendingTask: Task<Void, Never>?
    @ObservationIgnored private var shutdownPendingTask: Task<Void, Never>?
    @ObservationIgnored private var inFlightTask: Task<Void, Never>?
    @ObservationIgnored private var slotGuardTask: Task<Void, Never>?
    @ObservationIgnored private var activeEmotionTask: Task<Void, Never>?
    @ObservationIgnored private var emotionNoteTask: Task<Void, Never>?
    @ObservationIgnored private var kickDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var pendingEmotionReservationName: String?
    @ObservationIgnored private var actionSessionGeneration: UInt64 = 0
    @ObservationIgnored private var activeActionReservationId: UUID?
    @ObservationIgnored private var sessionSelectionGeneration: UInt64 = 0
    @ObservationIgnored private var retryAttemptGeneration: UInt64 = 0
    @ObservationIgnored private var volumeRequestSeq: UInt64 = 0

    init(
        vault: RobotVault = .shared,
        defaults: UserDefaults = .standard,
        vetbookCacheStore: VetbookCacheStore = .shared
    ) {
        self.vault = vault
        self.defaults = defaults
        self.vetbookCacheStore = vetbookCacheStore
        if defaults.object(forKey: Self.tofOverlayEnabledKey) != nil {
            self.isTofOverlayEnabled = defaults.bool(forKey: Self.tofOverlayEnabledKey)
        } else {
            self.isTofOverlayEnabled = true
        }
        if defaults.object(forKey: Self.tofOverlayOpacityKey) != nil {
            self.tofOverlayOpacity = Self.clampTofOverlayOpacity(
                defaults.double(forKey: Self.tofOverlayOpacityKey)
            )
        } else {
            self.tofOverlayOpacity = Self.defaultTofOverlayOpacity
        }
        self.cachedVetbooksByRobotId = vetbookCacheStore.loadAll()
        reloadPairedDucks()
    }

    static func clampTofOverlayOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultTofOverlayOpacity }
        return min(tofOverlayOpacityRange.upperBound, max(tofOverlayOpacityRange.lowerBound, value))
    }

    var activeSession: (any RobotSessionTransport)? {
        if let demoSession {
            return demoSession
        }
        return liveSession
    }

    var phase: ConnectionPhase {
        activeSession?.phase ?? .disconnected
    }

    var isConnected: Bool {
        phase.isConnected
    }

    var isActiveSessionReachableForSettings: Bool {
        phase.isConnected || phase == .configuringWifi
    }

    func preferences(for robotId: String) -> DuckPreferences {
        if isDemoMode, robotId == demoSession?.currentRobotId {
            return demoPreferences
        }
        return pairedDucks.first(where: { $0.robotId == robotId })?.preferences
            ?? vault.pairedDuck(for: robotId)?.preferences
            ?? DuckPreferences()
    }

    var activeDuckPreferences: DuckPreferences {
        if isDemoMode {
            return demoPreferences
        }
        if let robotId = currentRobotId {
            return preferences(for: robotId)
        }
        if let duck = lastConnectedDuck {
            return duck.preferences
        }
        return DuckPreferences()
    }

    var activeMaxLinearSpeed: Double {
        activeDuckPreferences.maxLinearSpeed
    }

    var isDemoMode: Bool {
        activeSession?.isDemoMode ?? false
    }

    var currentDuckName: String {
        activeSession?.currentDuckName ?? lastConnectedDuck?.name ?? "No Duck"
    }

    var canForceRetry: Bool {
        if let live = liveSession {
            switch live.phase {
            case .connected, .configuringWifi:
                return false
            case .disconnected, .scanning, .connectingBle, .authenticatingBle, .connectingLan, .connectingVideo, .error:
                return true
            }
        }
        if let demo = demoSession {
            return !demo.phase.isConnected
        }
        return lastConnectedDuck != nil
    }

    var currentRobotId: String? {
        activeSession?.currentRobotId
    }

    var currentIpAddress: String? {
        activeSession?.currentIpAddress
    }

    var telemetry: TelemetrySnapshot {
        activeSession?.telemetry ?? TelemetrySnapshot()
    }

    var videoSource: VideoFrameSource {
        activeSession?.videoSource ?? .none
    }

    var cockpitState: CockpitState {
        computeCockpitState()
    }

    var layoutCockpitState: CockpitState {
        cockpitState.layoutProjected(hasSitstand: telemetry.hasSitstand)
    }

    var canDrive: Bool {
        !telemetry.isRobotStateStale && Self.canDrive(for: layoutCockpitState)
    }

    var canLook: Bool {
        !telemetry.isRobotStateStale && Self.canLook(for: layoutCockpitState)
    }

    var canShowStop: Bool {
        !telemetry.isRobotStateStale && Self.canDrive(for: layoutCockpitState)
    }

    var canShowQuack: Bool {
        !telemetry.isRobotStateStale && Self.canLook(for: layoutCockpitState)
    }

    var availableEmotions: [String] {
        telemetry.availableEmotions
    }

    var availableKickSides: Set<KickSide> {
        telemetry.availableKickSides
    }

    var displayedActiveKickSide: KickSide? {
        cockpitState.runningKickSide ?? activeKickReservationSide
    }

    var isDrivingInputInhibited: Bool {
        displayedActiveKickSide != nil || activeEmotionName != nil || pendingEmotionReservationName != nil
    }

    var canShowKicks: Bool {
        !availableKickSides.isEmpty && canDrive
    }

    static func canTriggerEmotions(for state: CockpitState, availableEmotions: [String]) -> Bool {
        guard !availableEmotions.isEmpty else { return false }
        switch state {
        case .walking, .seated:
            return true
        default:
            return false
        }
    }

    var canTriggerEmotions: Bool {
        !telemetry.isRobotStateStale && Self.canTriggerEmotions(for: cockpitState, availableEmotions: availableEmotions)
    }

    static func canTriggerKick(
        _ side: KickSide,
        for state: CockpitState,
        availableKickSides: Set<KickSide>
    ) -> Bool {
        guard availableKickSides.contains(side) else { return false }
        if case .walking = state { return true }
        return false
    }

    func canTriggerKick(_ side: KickSide) -> Bool {
        !telemetry.isRobotStateStale
            && !isDrivingInputInhibited
            && Self.canTriggerKick(side, for: cockpitState, availableKickSides: availableKickSides)
    }

    var isCompactUtilityRowVisible: Bool {
        layoutCockpitState == .seated
    }

    var canSafeRest: Bool {
        let fallen = telemetry.robotState?.safety.fallen ?? false
        let pickedUp = telemetry.robotState?.safety.picked_up ?? false
        guard !fallen, !pickedUp, telemetry.hasSitstand else { return false }
        switch cockpitState {
        case .walking(let hasSitstand):
            return hasSitstand
        case .seated:
            return true
        default:
            return false
        }
    }

    var canShutdownFromRelaxMenu: Bool {
        let pickedUp = telemetry.robotState?.safety.picked_up ?? false
        guard !pickedUp else { return false }
        switch cockpitState {
        case .readyHome, .readySeated, .calibratingImu, .walking, .seated, .fallenParked:
            return true
        case .hardwareBlocked(_, let homed):
            return homed
        default:
            return false
        }
    }

    var shutdownConfirmationMode: ShutdownConfirmationMode? {
        let fallen = telemetry.robotState?.safety.fallen ?? false
        let pickedUp = telemetry.robotState?.safety.picked_up ?? false
        guard !pickedUp else { return nil }
        switch cockpitState {
        case .limp:
            return .immediateMotorsOff
        case .hardwareBlocked(_, let homed):
            return homed ? .immediateCutTorque : .immediateMotorsOff
        case .walking(let hasSitstand):
            return (hasSitstand && !fallen) ? .sitAndPowerOff : .immediateCutTorque
        case .seated:
            return (!fallen && telemetry.hasSitstand) ? .restAndPowerOff : .immediateCutTorque
        case .readyHome, .readySeated, .calibratingImu, .fallenParked:
            return .immediateCutTorque
        default:
            return nil
        }
    }

    var guidanceText: String? {
        if phase.isConnected && telemetry.shutdownOutcome == .requested {
            return telemetry.statusBanner ?? "Shutdown requested..."
        }
        if phase.isConnected && telemetry.isRobotStateStale {
            return "Waiting for robot state..."
        }
        switch cockpitState {
        case .offline:
            if !canForceRetry {
                if phase == .configuringWifi {
                    return telemetry.statusBanner ?? "Bluetooth connected · Configure Wi-Fi in Ducks"
                }
                return "Not connected · Open Ducks to pair or demo"
            }
            if isRetryingConnection {
                return telemetry.isPoweredOff
                    ? "Reconnecting to \(currentDuckName)..."
                    : "Retrying connection to \(currentDuckName)..."
            }
            if telemetry.shutdownOutcome == .unconfirmedLostConnection && phase == .disconnected {
                return "Connection lost · shutdown unconfirmed · Tap Reconnect"
            }
            if telemetry.isPoweredOff && phase == .disconnected {
                return "\(currentDuckName) powered off · Turn it on, then tap Reconnect"
            }
            switch phase {
            case .error(let detail):
                if let secs = telemetry.nextRetrySeconds, telemetry.isAutoReconnecting {
                    return secs > 0
                        ? "\(detail) · Retrying in \(secs)s..."
                        : "\(detail) · Retrying now..."
                }
                return detail
            case .connectingVideo, .connectingLan, .connectingBle, .authenticatingBle, .scanning:
                if let secs = telemetry.nextRetrySeconds, telemetry.isAutoReconnecting {
                    return secs > 0
                        ? "Connection lost · Retrying in \(secs)s..."
                        : "Reconnecting to \(currentDuckName)..."
                }
                if let banner = telemetry.statusBanner, !banner.isEmpty {
                    return banner
                }
                return "Reconnecting to \(currentDuckName)..."
            case .disconnected:
                if let secs = telemetry.nextRetrySeconds, telemetry.isAutoReconnecting {
                    return secs > 0
                        ? "Connection lost · Retrying in \(secs)s..."
                        : "Reconnecting to \(currentDuckName)..."
                }
                return "Disconnected from \(currentDuckName) · Tap Retry to reconnect"
            case .configuringWifi, .connected:
                return phase.shortLabel
            }
        case .syncing:
            return "Syncing robot state..."
        case .hardwareBlocked(let reason, _):
            return "Cannot power on · \(reason)"
        case .limp(let fallen):
            return fallen
                ? "Tipped over · Set upright & hold before Init"
                : "Motors off · Hold upright, then tap Init"
        case .initializing:
            return "Initializing motors... Hold steady (~2 s)"
        case .calibratingImu(let frozen):
            return frozen
                ? "Balance sensor stalled · Check Sensors or Relax"
                : "Hold robot still · Calibrating balance sensor..."
        case .readyHome(let hasPolicy):
            return hasPolicy
                ? "Ready · Hold or steady robot, then tap Walk"
                : "No walk policy loaded · Sensors active"
        case .readySeated(let hasPolicy):
            return hasPolicy
                ? "Held in seat · Hold robot, then tap Stand to rise"
                : "Held in seat · No walk policy loaded"
        case .walking:
            return nil
        case .sittingDown:
            return "Sitting down... Stay ready to steady"
        case .seated:
            return "Seated · Keep hands near to Stand, or drag to look"
        case .rising:
            return "Standing up... Stay ready to steady"
        case .runningSkill(let name):
            if KickSide(rawValue: name) != nil {
                return nil
            }
            return "Running \(name)..."
        case .pickedUp:
            return "Picked up · Walking paused. Set down to resume, or Hold"
        case .fallenRecovering:
            return "Fall detected · Recovering... Keep hands clear"
        case .fallenParked(let disarmed):
            return disarmed
                ? "Policy stopped · Set upright to continue"
                : "Tipped over · Tap Hold before lifting, or stand upright"
        case .resting(let homed):
            return homed
                ? "Resting · Easing down before cutting torque..."
                : "Motors off · Finishing motor reset..."
        case .shuttingDown(let homed):
            return homed
                ? "Shutting down · Easing down before power-off..."
                : "Shutting down · Powering off robot..."
        }
    }

    var guidanceTone: GuidanceTone {
        if phase.isConnected && (telemetry.isRobotStateStale || telemetry.shutdownOutcome == .requested) {
            return .caution
        }
        switch cockpitState {
        case .offline:
            guard canForceRetry else {
                return phase == .configuringWifi ? .caution : .neutral
            }
            if telemetry.shutdownOutcome == .unconfirmedLostConnection && phase == .disconnected && !isRetryingConnection {
                return .caution
            }
            if telemetry.isPoweredOff && phase == .disconnected && !isRetryingConnection {
                return .neutral
            }
            if case .error = phase {
                return .danger
            }
            return .caution
        case .hardwareBlocked, .fallenRecovering:
            return .danger
        case .fallenParked(let disarmed):
            return disarmed ? .caution : .danger
        case .limp(let fallen):
            return fallen ? .caution : .neutral
        case .calibratingImu(let frozen):
            return frozen ? .caution : .neutral
        case .readyHome(let hasPolicy), .readySeated(let hasPolicy):
            return hasPolicy ? .neutral : .caution
        case .pickedUp, .shuttingDown:
            return .caution
        default:
            return .neutral
        }
    }

    var discoveredDucks: [DiscoveredDuck] {
        bleManager.discoveredDucks
    }

    var unpairedDiscoveredDucks: [DiscoveredDuck] {
        Self.filterUnpairedDiscoveredDucks(bleManager.discoveredDucks, pairedDucks: pairedDucks)
    }

    static func isAlreadyPaired(_ discovered: DiscoveredDuck, in pairedDucks: [PairedDuck]) -> Bool {
        let discoveredNameLower = discovered.name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isGenericFallbackName = discoveredNameLower.isEmpty
            || discoveredNameLower == "microduck"
            || discoveredNameLower.hasPrefix("microduck ")

        for paired in pairedDucks {
            if let pid = paired.peripheralId, pid == discovered.id {
                return true
            }
            if let advIp = discovered.advInfo.ipv4, !advIp.isEmpty,
               let lastIp = paired.lastIp, !lastIp.isEmpty,
               advIp == lastIp {
                return true
            }
            if !isGenericFallbackName {
                let pairedNameLower = paired.name
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let pairedIdLower = paired.robotId
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if discoveredNameLower == pairedNameLower || discoveredNameLower == pairedIdLower {
                    return true
                }
            }
        }
        return false
    }

    static func filterUnpairedDiscoveredDucks(
        _ discovered: [DiscoveredDuck],
        pairedDucks: [PairedDuck]
    ) -> [DiscoveredDuck] {
        discovered.filter { !isAlreadyPaired($0, in: pairedDucks) }
    }

    var isBluetoothScanning: Bool {
        bleManager.isScanning
    }

    var bluetoothStateText: String {
        bleManager.stateDescription
    }

    var demoSessionInstance: DemoRobotSession? {
        demoSession
    }

    var motorThermalLevel: ThermalAlertLevel {
        guard let motors = telemetry.health?.motors else { return .normal }
        if motors.isHot { return .hot }
        if motors.isWarning { return .warm }
        return .normal
    }

    var thermalBannerText: String? {
        guard let motors = telemetry.health?.motors else { return nil }
        let tempText = String(format: "%.0f °C", motors.max_c)
        if motors.isHot {
            return "Hot servo (\(motors.hottest) \(tempText)) — rest \(currentDuckName) and cool below 40 °C."
        }
        if motors.isWarning {
            return "Warm servo (\(motors.hottest) \(tempText)) — keep runs under 2–3 min."
        }
        return nil
    }

    // MARK: - Pairing & Session Switching

    func reloadPairedDucks() {
        let ducks = vault.loadPairedDucks()
        pairedDucks = ducks
        bleManager.setKnownPeripheralIds(ducks.compactMap(\.peripheralId))
        if let current = lastConnectedDuck {
            if let updated = ducks.first(where: { $0.robotId == current.robotId }) {
                lastConnectedDuck = updated
            } else {
                lastConnectedDuck = mostRecentConnectedDuck(in: ducks)
            }
        } else {
            lastConnectedDuck = mostRecentConnectedDuck(in: ducks)
        }
    }

    func startBleScan() {
        bleManager.startScan()
    }

    func stopBleScan() {
        bleManager.stopScan()
    }

    func startDemoMode(startWalking: Bool = false) {
        sessionSelectionGeneration &+= 1
        let selectionGen = sessionSelectionGeneration
        connectingRobotId = nil

        if liveSession == nil && demoSession == nil {
            activateDemoSession(startWalking: startWalking)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.stopActiveLiveSessionIfAny()
            await self.stopDemoModeIfAny()
            guard self.sessionSelectionGeneration == selectionGen else { return }
            self.activateDemoSession(startWalking: startWalking)
        }
    }

    private func activateDemoSession(startWalking: Bool) {
        resetCockpitLatches()
        demoPreferences = DuckPreferences()
        let demo = DemoRobotSession(startWalking: startWalking)
        demo.onStateUpdated = { [weak self] in
            self?.reconcileCockpitState()
        }
        demo.connect()
        self.demoSession = demo
        self.selectedVetbookRobotId = demo.currentRobotId
        self.isDucksSheetPresented = false
        self.reconcileCockpitState()
        demo.setVetbookVisible(vetbookVisible)
        QuackHaptics.success()
    }

    @discardableResult
    func pairAndConnect(setupCodeRaw: String, peripheralId: UUID? = nil) async throws -> PairedDuck {
        let parsed = try QuackDeckCore.parseSetupCode(setupCodeRaw)
        let existing = vault.pairedDuck(for: parsed.robotId)

        let targetPeripheralId: UUID?
        if let peripheralId {
            targetPeripheralId = peripheralId
        } else if let savedPid = existing?.peripheralId {
            targetPeripheralId = savedPid
        } else {
            let connectable = bleManager.discoveredDucks.filter(\.isConnectable)
            if connectable.count > 1 {
                throw BleManagerError.disconnected("Multiple nearby ducks found. Pick the specific Bluetooth duck in Ducks.")
            }
            targetPeripheralId = connectable.first?.id
        }

        let matchedDiscovered = bleManager.discoveredDucks.first(where: { $0.id == targetPeripheralId })
        let duckName = matchedDiscovered?.name
            ?? existing?.name
            ?? parsed.robotId

        let candidateDuck = PairedDuck(
            robotId: parsed.robotId,
            name: duckName,
            lastIp: matchedDiscovered?.advInfo.ipv4 ?? existing?.lastIp,
            peripheralId: targetPeripheralId,
            pairedAt: existing?.pairedAt ?? Date(),
            lastConnectedAt: existing?.lastConnectedAt,
            preferences: existing?.preferences ?? DuckPreferences()
        )

        let outcomeSession = await connectDuckSession(candidateDuck, pskHex: parsed.pskHex)
        guard let outcomeSession else {
            throw BleManagerError.disconnected("Connection was superseded by another duck selection.")
        }
        if outcomeSession.phase.isConnected || outcomeSession.phase == .configuringWifi {
            let savedDuck = PairedDuck(
                robotId: parsed.robotId,
                name: outcomeSession.currentDuckName.isEmpty ? duckName : outcomeSession.currentDuckName,
                lastIp: outcomeSession.currentIpAddress ?? candidateDuck.lastIp,
                peripheralId: targetPeripheralId,
                pairedAt: existing?.pairedAt ?? Date(),
                lastConnectedAt: Date(),
                preferences: existing?.preferences ?? DuckPreferences()
            )
            try vault.save(duck: savedDuck, pskHex: parsed.pskHex)
            lastConnectedDuck = savedDuck
            reloadPairedDucks()
            return savedDuck
        }
        if case .error(let detail) = outcomeSession.phase {
            throw BleManagerError.disconnected(outcomeSession.telemetry.lastError ?? detail)
        }
        throw BleManagerError.disconnected(outcomeSession.telemetry.lastError ?? "Could not authenticate with duck.")
    }

    func connectToPairedDuck(_ duck: PairedDuck) async {
        do {
            guard let pskHex = try vault.pskHex(for: duck.robotId) else {
                activeAlertMessage = "No setup key found for \(duck.name). Pair again with the setup code."
                return
            }
            _ = await connectDuckSession(duck, pskHex: pskHex)
        } catch {
            activeAlertMessage = error.localizedDescription
            reconcileCockpitState()
        }
    }

    @discardableResult
    private func connectDuckSession(_ duck: PairedDuck, pskHex: String) async -> LiveRobotSession? {
        sessionSelectionGeneration &+= 1
        let selectionGen = sessionSelectionGeneration
        connectingRobotId = duck.robotId
        stopAllMotion()

        await stopDemoModeIfAny()
        await stopActiveLiveSessionIfAny()

        guard sessionSelectionGeneration == selectionGen else {
            return nil
        }

        resetCockpitLatches()
        lastConnectedDuck = duck
        selectedVetbookRobotId = duck.robotId
        vetbookSessionBaselineByRobotId.removeValue(forKey: duck.robotId)
        flushFailureCountByRobotId.removeValue(forKey: duck.robotId)
        nextFlushAllowedAtByRobotId.removeValue(forKey: duck.robotId)
        isFlushHaltedRefusalByRobotId.removeValue(forKey: duck.robotId)
        pendingNotesSyncError = nil

        let session = LiveRobotSession(bleManager: bleManager, vault: vault)
        session.onStateUpdated = { [weak self, weak session] in
            guard let self, self.liveSession === session else { return }
            self.reconcileCockpitState()
        }
        session.setVetbookVisible(vetbookVisible)
        liveSession = session

        await session.connectToPairedDuck(duck, pskHex: pskHex)
        guard sessionSelectionGeneration == selectionGen, liveSession === session else {
            return nil
        }
        if connectingRobotId == duck.robotId {
            connectingRobotId = nil
        }
        reloadPairedDucks()
        reconcileCockpitState()
        return session
    }

    func connectViaBle(peripheralId: UUID, setupCodeRaw: String) async throws {
        let parsed = try QuackDeckCore.parseSetupCode(setupCodeRaw)
        sessionSelectionGeneration &+= 1
        let selectionGen = sessionSelectionGeneration
        connectingRobotId = parsed.robotId
        stopAllMotion()

        await stopDemoModeIfAny()
        await stopActiveLiveSessionIfAny()

        guard sessionSelectionGeneration == selectionGen else {
            throw BleManagerError.disconnected("Connection was superseded by another duck selection.")
        }

        resetCockpitLatches()
        vetbookSessionBaselineByRobotId.removeValue(forKey: parsed.robotId)
        flushFailureCountByRobotId.removeValue(forKey: parsed.robotId)
        nextFlushAllowedAtByRobotId.removeValue(forKey: parsed.robotId)
        isFlushHaltedRefusalByRobotId.removeValue(forKey: parsed.robotId)
        pendingNotesSyncError = nil

        let existing = vault.pairedDuck(for: parsed.robotId)
        let discoveredName = bleManager.discoveredDucks.first(where: { $0.id == peripheralId })?.name
        let duck = PairedDuck(
            robotId: parsed.robotId,
            name: discoveredName ?? existing?.name ?? parsed.robotId,
            lastIp: bleManager.discoveredDucks.first(where: { $0.id == peripheralId })?.advInfo.ipv4 ?? existing?.lastIp,
            peripheralId: peripheralId,
            pairedAt: existing?.pairedAt ?? Date(),
            lastConnectedAt: existing?.lastConnectedAt,
            preferences: existing?.preferences ?? DuckPreferences()
        )
        lastConnectedDuck = duck

        let session = LiveRobotSession(bleManager: bleManager, vault: vault)
        session.onStateUpdated = { [weak self, weak session] in
            guard let self, self.liveSession === session else { return }
            self.reconcileCockpitState()
        }
        liveSession = session

        await session.connectViaBle(
            peripheralId: peripheralId,
            robotId: parsed.robotId,
            pskHex: parsed.pskHex,
            fallbackName: discoveredName
        )

        guard sessionSelectionGeneration == selectionGen, liveSession === session else {
            throw BleManagerError.disconnected("Connection was superseded by another duck selection.")
        }
        if connectingRobotId == parsed.robotId {
            connectingRobotId = nil
        }

        if session.phase.isConnected || session.phase == .configuringWifi {
            let savedDuck = PairedDuck(
                robotId: parsed.robotId,
                name: session.currentDuckName.isEmpty ? duck.name : session.currentDuckName,
                lastIp: session.currentIpAddress ?? duck.lastIp,
                peripheralId: peripheralId,
                pairedAt: existing?.pairedAt ?? Date(),
                lastConnectedAt: Date(),
                preferences: existing?.preferences ?? DuckPreferences()
            )
            try vault.save(duck: savedDuck, pskHex: parsed.pskHex)
            lastConnectedDuck = savedDuck
        }
        reloadPairedDucks()
        reconcileCockpitState()
        if case .error(let detail) = session.phase {
            throw BleManagerError.disconnected(session.telemetry.lastError ?? detail)
        }
    }

    func forceReconnect() async {
        stopAllMotion()
        pendingConfirmation = nil
        resetCockpitLatches()

        retryAttemptGeneration &+= 1
        let retryGen = retryAttemptGeneration

        if let demo = demoSession {
            isRetryingConnection = true
            defer {
                if retryAttemptGeneration == retryGen {
                    isRetryingConnection = false
                }
                reconcileCockpitState()
            }
            await demo.forceReconnect()
            return
        }

        if let live = liveSession {
            isRetryingConnection = true
            defer {
                if retryAttemptGeneration == retryGen {
                    isRetryingConnection = false
                }
                reloadPairedDucks()
                reconcileCockpitState()
            }
            await live.forceReconnect()
            return
        }

        guard let duck = lastConnectedDuck ?? mostRecentConnectedDuck(in: pairedDucks) else {
            activeAlertMessage = "No paired duck available to reconnect."
            return
        }

        isRetryingConnection = true
        defer {
            if retryAttemptGeneration == retryGen {
                isRetryingConnection = false
            }
            reconcileCockpitState()
        }
        await connectToPairedDuck(duck)
    }

    func forgetDuck(_ duck: PairedDuck) throws {
        if currentRobotId == duck.robotId {
            Task { @MainActor in
                await self.disconnect()
            }
        }
        try vault.remove(robotId: duck.robotId)
        vetbookCacheStore.delete(robotId: duck.robotId)
        cachedVetbooksByRobotId.removeValue(forKey: duck.robotId)
        vetbookSessionBaselineByRobotId.removeValue(forKey: duck.robotId)
        if selectedVetbookRobotId == duck.robotId {
            selectedVetbookRobotId = nil
        }
        reloadPairedDucks()
    }

    func disconnect() async {
        sessionSelectionGeneration &+= 1
        let selectionGen = sessionSelectionGeneration
        connectingRobotId = nil
        stopAllMotion()
        await stopDemoModeIfAny()
        await stopActiveLiveSessionIfAny()
        guard sessionSelectionGeneration == selectionGen else { return }
        resetCockpitLatches()
        reconcileCockpitState()
    }

    // MARK: - Wi-Fi Provisioning

    func scanWifiNetworks() async throws -> [WifiNetwork] {
        guard let session = activeSession else {
            throw BleManagerError.disconnected("Connect to a duck first.")
        }
        return try await session.scanWifiNetworks()
    }

    func connectWifi(ssid: String, psk: String?) async throws -> ConnectResult {
        guard let session = activeSession else {
            throw BleManagerError.disconnected("Connect to a duck first.")
        }
        let result = try await session.connectWifi(ssid: ssid, psk: psk)
        reloadPairedDucks()
        return result
    }

    func forgetWifi(ssid: String) async throws -> Bool {
        guard let session = activeSession else {
            throw BleManagerError.disconnected("Connect to a duck first.")
        }
        return try await session.forgetWifi(ssid: ssid)
    }

    func refreshNetStatus() async {
        await activeSession?.refreshNetStatus()
    }

    // MARK: - Per-Robot Preferences & Speaker Volume

    func updateMaxLinearSpeed(_ speed: Double, for robotId: String) {
        let clamped = DuckPreferences.clampLinearSpeed(speed)
        if isDemoMode, robotId == demoSession?.currentRobotId {
            demoPreferences.maxLinearSpeed = clamped
        } else {
            vault.updatePreferences(robotId: robotId, preferences: DuckPreferences(maxLinearSpeed: clamped))
            reloadPairedDucks()
        }
        if robotId == currentRobotId && (stickForward != 0 || strafeLeft != 0) {
            pushCombinedMove()
        }
    }

    func resetPreferences(for robotId: String) {
        updateMaxLinearSpeed(DuckPreferences.defaultMaxLinearSpeed, for: robotId)
    }

    func refreshSpeakerVolume() async {
        guard isActiveSessionReachableForSettings, let session = activeSession else { return }
        await session.refreshVolume()
    }

    @discardableResult
    func setSpeakerVolume(_ volume: UInt8) async throws -> VolumeResult {
        guard isActiveSessionReachableForSettings, let session = activeSession else {
            throw BleManagerError.disconnected("Connect to a duck first.")
        }
        volumeRequestSeq &+= 1
        let seq = volumeRequestSeq
        do {
            let result = try await session.setSpeakerVolume(volume)
            guard volumeRequestSeq == seq else {
                throw CancellationError()
            }
            return result
        } catch {
            guard volumeRequestSeq == seq else {
                throw CancellationError()
            }
            throw error
        }
    }

    func playTestQuack() async {
        guard isActiveSessionReachableForSettings, let session = activeSession else { return }
        QuackHaptics.light()
        await session.playTestQuack()
    }

    // MARK: - Controls & Safety

    func setSensorsVisible(_ visible: Bool) {
        activeSession?.setSensorsVisible(visible)
    }

    // MARK: - Vet Book Management

    /// Cockpit HUD & tab bar alert reflects only the actively connected duck.
    var activeDuckHasHardwareTrips: Bool {
        guard let session = activeSession,
              session.phase.isConnected || session.phase == .configuringWifi,
              let robotId = session.currentRobotId else {
            return false
        }
        guard let book = session.telemetry.vetbook ?? (!session.isDemoMode ? cachedVetbooksByRobotId[robotId]?.book : nil) else {
            return false
        }
        return VetbookAnalytics.totalTrips(in: book) > 0
    }

    func vetbookNoteDraft(for robotId: String?) -> String {
        let key = robotId ?? "__none__"
        return vetbookNoteDraftsByRobotId[key] ?? ""
    }

    func setVetbookNoteDraft(_ text: String, for robotId: String?) {
        let key = robotId ?? "__none__"
        vetbookNoteDraftsByRobotId[key] = text
    }

    func clearVetbookNoteDraftIfUnchanged(_ submittedText: String, for robotId: String?) {
        let key = robotId ?? "__none__"
        if vetbookNoteDraftsByRobotId[key] == submittedText {
            vetbookNoteDraftsByRobotId[key] = ""
        }
    }

    var vetbookDuckOptions: [VetbookDuckOption] {
        var options: [VetbookDuckOption] = []
        var seen = Set<String>()

        if isDemoMode, let demoId = currentRobotId {
            options.append(VetbookDuckOption(robotId: demoId, name: currentDuckName, isActive: true))
            seen.insert(demoId)
        } else if let activeId = currentRobotId {
            options.append(VetbookDuckOption(robotId: activeId, name: currentDuckName, isActive: true))
            seen.insert(activeId)
        }

        for duck in pairedDucks where !seen.contains(duck.robotId) {
            options.append(VetbookDuckOption(robotId: duck.robotId, name: duck.name, isActive: false))
            seen.insert(duck.robotId)
        }

        for cached in cachedVetbooksByRobotId.values.sorted(by: { $0.fetchedAt > $1.fetchedAt }) where !seen.contains(cached.robotId) {
            options.append(VetbookDuckOption(robotId: cached.robotId, name: cached.duckName, isActive: false))
            seen.insert(cached.robotId)
        }

        return options
    }

    var effectiveVetbookRobotId: String? {
        if let selected = selectedVetbookRobotId {
            if isDemoMode && selected == currentRobotId {
                return selected
            }
            if selected == currentRobotId
                || pairedDucks.contains(where: { $0.robotId == selected })
                || cachedVetbooksByRobotId[selected] != nil {
                return selected
            }
        }
        if isDemoMode {
            return currentRobotId
        }
        return currentRobotId
            ?? lastConnectedDuck?.robotId
            ?? pairedDucks.first?.robotId
            ?? cachedVetbooksByRobotId.values.max(by: { $0.fetchedAt < $1.fetchedAt })?.robotId
    }

    var activeVetbookContext: ActiveVetbookContext {
        guard let robotId = effectiveVetbookRobotId else {
            return ActiveVetbookContext(
                robotId: nil,
                duckName: "No Duck",
                book: nil,
                fetchedAt: nil,
                isLive: false,
                isDemo: false,
                isUnsupported: false,
                pendingNotes: [],
                sessionBaseline: nil,
                sessionStartedAt: nil
            )
        }

        let isTargetsActiveSession = (currentRobotId == robotId)
        let activeIdentity = activeSession.map { ObjectIdentifier($0 as AnyObject) }
        let rawBaseline = vetbookSessionBaselineByRobotId[robotId]
        let matchingBaseline: VetbookSessionBaselineEntry? = {
            guard isTargetsActiveSession, let activeIdentity, let rawBaseline,
                  rawBaseline.sessionIdentity == activeIdentity else {
                return nil
            }
            return rawBaseline
        }()

        if isDemoMode && isTargetsActiveSession {
            return ActiveVetbookContext(
                robotId: robotId,
                duckName: currentDuckName,
                book: telemetry.vetbook,
                fetchedAt: telemetry.vetbookFetchedAt,
                isLive: phase.isConnected,
                isDemo: true,
                isUnsupported: false,
                pendingNotes: [],
                sessionBaseline: matchingBaseline?.book,
                sessionStartedAt: matchingBaseline?.startedAt
            )
        }

        let cached = cachedVetbooksByRobotId[robotId]
        let paired = pairedDucks.first(where: { $0.robotId == robotId })
        let name = isTargetsActiveSession
            ? currentDuckName
            : (paired?.name ?? cached?.duckName ?? robotId)

        let liveBook = isTargetsActiveSession ? telemetry.vetbook : nil
        let book = liveBook ?? cached?.book
        let fetchedAt = (isTargetsActiveSession ? telemetry.vetbookFetchedAt : nil) ?? cached?.fetchedAt
        let isLive = isTargetsActiveSession && (phase.isConnected || phase == .configuringWifi) && telemetry.vetbook != nil
        let isUnsupported = isTargetsActiveSession && telemetry.vetbookUnsupported && book == nil

        return ActiveVetbookContext(
            robotId: robotId,
            duckName: name,
            book: book,
            fetchedAt: fetchedAt,
            isLive: isLive,
            isDemo: false,
            isUnsupported: isUnsupported,
            pendingNotes: cached?.pendingNotes ?? [],
            sessionBaseline: matchingBaseline?.book,
            sessionStartedAt: matchingBaseline?.startedAt
        )
    }

    func hasCachedOrLiveVetbook(for robotId: String) -> Bool {
        if currentRobotId == robotId && telemetry.vetbook != nil {
            return true
        }
        return cachedVetbooksByRobotId[robotId] != nil
    }

    func setVetbookVisible(_ visible: Bool) {
        vetbookVisible = visible
        activeSession?.setVetbookVisible(visible)
        if visible, !isDemoMode, let robotId = currentRobotId, phase.isConnected || phase == .configuringWifi {
            Task { @MainActor [weak self] in
                await self?.flushPendingVetbookNotes(for: robotId, force: false)
            }
        }
    }

    func refreshVetbook() async {
        guard let session = activeSession else { return }
        isRefreshingVetbook = true
        defer { isRefreshingVetbook = false }
        await session.refreshVetbook()
        syncVetbookFromActiveSession()
    }

    func resetVetbookSessionBaseline(for robotId: String) {
        guard let session = activeSession, session.currentRobotId == robotId else { return }
        guard let contextBook = session.telemetry.vetbook ?? (!session.isDemoMode ? cachedVetbooksByRobotId[robotId]?.book : nil) else {
            return
        }
        vetbookSessionBaselineByRobotId[robotId] = VetbookSessionBaselineEntry(
            sessionIdentity: ObjectIdentifier(session as AnyObject),
            book: contextBook,
            startedAt: Date()
        )
    }

    @discardableResult
    func addVetbookNote(_ text: String, forRobotId robotId: String?) async -> VetbookNoteOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failed("Write a note first.")
        }

        let targetId = robotId ?? effectiveVetbookRobotId
        let isTargetsActive = (targetId != nil && targetId == currentRobotId)

        if isTargetsActive, let session = activeSession, (phase.isConnected || phase == .configuringWifi) {
            let preEvents = session.telemetry.vetbook?.events ?? []
            do {
                let result = try await session.addVetbookNote(trimmed)
                syncVetbookFromActiveSession()
                if result.accepted {
                    QuackHaptics.success()
                    return .sent(isDemoMode ? "Stamped to Demo Vet Book" : "Stamped to robot vet book")
                }
                QuackHaptics.error()
                return .refused(result.reason ?? "The robot refused that note.")
            } catch {
                if isDemoMode {
                    QuackHaptics.error()
                    return .failed(error.localizedDescription)
                }
                if session.phase.isConnected || session.phase == .configuringWifi {
                    await session.refreshVetbook()
                    syncVetbookFromActiveSession()
                    let postEvents = session.telemetry.vetbook?.events ?? []
                    if Vetbook.hasNewMatchingNote(before: preEvents, after: postEvents, text: trimmed) {
                        QuackHaptics.success()
                        return .sent("Confirmed in robot vet book")
                    }
                }
                QuackHaptics.warning()
                return .uncertain("Delivery unconfirmed · Refresh the log before retrying so the note is not stamped twice.")
            }
        }

        guard !isDemoMode, let queueRobotId = targetId else {
            return .failed("Connect to a duck before stamping a note.")
        }

        let duckName = pairedDucks.first(where: { $0.robotId == queueRobotId })?.name
            ?? cachedVetbooksByRobotId[queueRobotId]?.duckName
            ?? queueRobotId
        let pending = PendingVetbookNote(text: trimmed)
        do {
            let updated = try vetbookCacheStore.enqueuePendingNote(
                robotId: queueRobotId,
                duckName: duckName,
                note: pending
            )
            cachedVetbooksByRobotId[queueRobotId] = updated
            QuackHaptics.light()
            return .queuedOffline("Saved offline · will sync on next connection")
        } catch {
            QuackHaptics.error()
            return .failed("Could not save note offline: \(error.localizedDescription)")
        }
    }

    func removePendingVetbookNote(robotId: String, noteId: UUID) {
        guard sendingPendingNoteId != noteId else { return }
        let existingCached = cachedVetbooksByRobotId[robotId]
        let existingIndex = existingCached?.pendingNotes.firstIndex(where: { $0.id == noteId })
        let existingNote = existingIndex.flatMap { existingCached?.pendingNotes[$0] }
        let duckName = pairedDucks.first(where: { $0.robotId == robotId })?.name
            ?? existingCached?.duckName
            ?? robotId

        do {
            if let updated = try vetbookCacheStore.removePendingNote(robotId: robotId, noteId: noteId) {
                cachedVetbooksByRobotId[robotId] = updated
            }
            if let existingNote, let existingIndex {
                lastRemovedPendingNote = RemovedPendingVetbookNote(
                    robotId: robotId,
                    duckName: duckName,
                    note: existingNote,
                    index: existingIndex
                )
            }
            if cachedVetbooksByRobotId[robotId]?.pendingNotes.isEmpty ?? true {
                pendingNotesSyncError = nil
                isFlushHaltedRefusalByRobotId[robotId] = false
            }
            QuackHaptics.light()
        } catch {
            pendingNotesSyncError = "Could not remove note: \(error.localizedDescription)"
        }
    }

    func undoRemovePendingVetbookNote() {
        guard let removed = lastRemovedPendingNote else { return }
        do {
            let updated = try vetbookCacheStore.insertPendingNote(
                robotId: removed.robotId,
                duckName: removed.duckName,
                note: removed.note,
                at: removed.index
            )
            cachedVetbooksByRobotId[removed.robotId] = updated
            lastRemovedPendingNote = nil
            QuackHaptics.light()
        } catch {
            pendingNotesSyncError = "Could not restore note: \(error.localizedDescription)"
        }
    }

    func dismissRemovedPendingNoteUndo() {
        lastRemovedPendingNote = nil
    }

    func flushPendingVetbookNotes(for robotId: String, force: Bool = false, onlyNoteId: UUID? = nil) async {
        guard !isFlushingVetbookNotes,
              !isDemoMode,
              let live = liveSession,
              live.currentRobotId == robotId,
              (live.phase.isConnected || live.phase == .configuringWifi) else {
            return
        }
        guard !(cachedVetbooksByRobotId[robotId]?.pendingNotes.isEmpty ?? true) else { return }

        if force {
            flushFailureCountByRobotId[robotId] = 0
            nextFlushAllowedAtByRobotId[robotId] = nil
            isFlushHaltedRefusalByRobotId[robotId] = false
            pendingNotesSyncError = nil
        } else {
            if isFlushHaltedRefusalByRobotId[robotId] == true { return }
            if let nextAllowed = nextFlushAllowedAtByRobotId[robotId], Date() < nextAllowed {
                return
            }
        }

        isFlushingVetbookNotes = true
        defer {
            sendingPendingNoteId = nil
            isFlushingVetbookNotes = false
        }

        while true {
            guard live.currentRobotId == robotId,
                  (live.phase.isConnected || live.phase == .configuringWifi) else {
                break
            }
            let currentQueue = cachedVetbooksByRobotId[robotId]?.pendingNotes ?? []
            let nextNote: PendingVetbookNote? = {
                if let onlyNoteId {
                    return currentQueue.first(where: { $0.id == onlyNoteId })
                }
                return currentQueue.first
            }()
            guard let note = nextNote else { break }

            if !force && note.deliveryUncertain {
                isFlushHaltedRefusalByRobotId[robotId] = true
                pendingNotesSyncError = "Delivery unconfirmed · Check log before retrying or removing."
                break
            }
            if note.deliveryUncertain,
               let cleared = try? vetbookCacheStore.markPendingNoteUncertain(robotId: robotId, noteId: note.id, uncertain: false) {
                cachedVetbooksByRobotId[robotId] = cleared
            }

            let preEvents = live.telemetry.vetbook?.events ?? []
            sendingPendingNoteId = note.id
            do {
                let result = try await live.addVetbookNote(note.text)
                sendingPendingNoteId = nil
                if result.accepted {
                    flushFailureCountByRobotId[robotId] = 0
                    nextFlushAllowedAtByRobotId[robotId] = nil
                    isFlushHaltedRefusalByRobotId[robotId] = false
                    pendingNotesSyncError = nil
                    do {
                        if let updated = try vetbookCacheStore.removePendingNote(robotId: robotId, noteId: note.id) {
                            cachedVetbooksByRobotId[robotId] = updated
                        }
                    } catch {
                        if let marked = try? vetbookCacheStore.markPendingNoteUncertain(robotId: robotId, noteId: note.id, uncertain: true) {
                            cachedVetbooksByRobotId[robotId] = marked
                        }
                        isFlushHaltedRefusalByRobotId[robotId] = true
                        pendingNotesSyncError = "Synced to robot, but local queue update failed. Check log before retrying."
                        break
                    }
                    if onlyNoteId != nil { break }
                } else {
                    isFlushHaltedRefusalByRobotId[robotId] = true
                    pendingNotesSyncError = "Robot refused queued note: \(result.reason ?? "rejected")"
                    break
                }
            } catch {
                sendingPendingNoteId = nil
                if live.phase.isConnected || live.phase == .configuringWifi {
                    await live.refreshVetbook()
                    syncVetbookFromActiveSession()
                    let postEvents = live.telemetry.vetbook?.events ?? []
                    if Vetbook.hasNewMatchingNote(before: preEvents, after: postEvents, text: note.text) {
                        if let updated = try? vetbookCacheStore.removePendingNote(robotId: robotId, noteId: note.id) {
                            cachedVetbooksByRobotId[robotId] = updated
                        }
                        flushFailureCountByRobotId[robotId] = 0
                        nextFlushAllowedAtByRobotId[robotId] = nil
                        isFlushHaltedRefusalByRobotId[robotId] = false
                        pendingNotesSyncError = nil
                        if onlyNoteId != nil { break }
                        continue
                    }
                }
                if let marked = try? vetbookCacheStore.markPendingNoteUncertain(robotId: robotId, noteId: note.id, uncertain: true) {
                    cachedVetbooksByRobotId[robotId] = marked
                }
                isFlushHaltedRefusalByRobotId[robotId] = true
                pendingNotesSyncError = "Delivery unconfirmed · Check log before retrying or removing."
                break
            }
        }
        syncVetbookFromActiveSession()
    }

    func fetchAccountStatus() async -> AccountStatusResult? {
        await activeSession?.fetchAccountStatus()
    }

    func shareVetbookPublic(listed: Bool) async throws -> VetbookShareResult {
        guard let session = activeSession else {
            throw BleManagerError.disconnected("Connect to a duck first.")
        }
        return try await session.shareVetbook(listed: listed)
    }

    func canOpenJointInXRay(jointName: String) -> Bool {
        resolveMotorRecordForXRay(jointName: jointName) != nil
    }

    func openJointInXRay(jointName: String, isLandscape: Bool) {
        guard let motor = resolveMotorRecordForXRay(jointName: jointName) else { return }
        selectedXRayJointId = motor.id
        if let activeId = currentRobotId {
            selectedVetbookRobotId = activeId
        }
        selectedVetbookSubtab = .xray
        if isLandscape {
            stopAllMotion()
            isLandscapeVetbookPresented = true
        } else {
            pendingPortraitTabRequest = .vetBook
        }
    }

    private func resolveMotorRecordForXRay(jointName: String) -> VetbookMotorRecord? {
        guard let session = activeSession,
              let robotId = session.currentRobotId,
              let book = session.telemetry.vetbook ?? (!session.isDemoMode ? cachedVetbooksByRobotId[robotId]?.book : nil) else {
            return nil
        }
        if let exact = book.motors.first(where: { $0.joint == jointName }) {
            return exact
        }
        if let ci = book.motors.first(where: { $0.joint.caseInsensitiveCompare(jointName) == .orderedSame }) {
            return ci
        }
        if let idx = MicroduckJoints.defaultNames.firstIndex(where: { $0.caseInsensitiveCompare(jointName) == .orderedSame }),
           idx < MicroduckJoints.defaultIds.count {
            return book.motor(forId: MicroduckJoints.defaultIds[idx])
        }
        return nil
    }

    func openVetbookForDuck(_ duck: PairedDuck, isLandscape: Bool) {
        selectedVetbookRobotId = duck.robotId
        if isLandscape {
            stopAllMotion()
            isLandscapeVetbookPresented = true
        } else {
            pendingPortraitTabRequest = .vetBook
        }
    }

    private func syncVetbookFromActiveSession() {
        guard let session = activeSession,
              let robotId = session.currentRobotId,
              let book = session.telemetry.vetbook else {
            return
        }

        let sessionId = ObjectIdentifier(session as AnyObject)
        if vetbookSessionBaselineByRobotId[robotId]?.sessionIdentity != sessionId {
            vetbookSessionBaselineByRobotId[robotId] = VetbookSessionBaselineEntry(
                sessionIdentity: sessionId,
                book: book,
                startedAt: Date()
            )
        }

        if !session.isDemoMode {
            let existing = cachedVetbooksByRobotId[robotId]
            if existing?.book != book || existing?.duckName != session.currentDuckName {
                if let updated = try? vetbookCacheStore.saveBook(
                    book,
                    robotId: robotId,
                    duckName: session.currentDuckName,
                    fetchedAt: session.telemetry.vetbookFetchedAt ?? Date()
                ) {
                    cachedVetbooksByRobotId[robotId] = updated
                }
            }
            if (session.phase.isConnected || session.phase == .configuringWifi),
               !(cachedVetbooksByRobotId[robotId]?.pendingNotes.isEmpty ?? true),
               !isFlushingVetbookNotes,
               isFlushHaltedRefusalByRobotId[robotId] != true {
                let allowedAt = nextFlushAllowedAtByRobotId[robotId] ?? .distantPast
                if Date() >= allowedAt {
                    Task { @MainActor [weak self] in
                        await self?.flushPendingVetbookNotes(for: robotId, force: false)
                    }
                }
            }
        }
    }

    /// Updates virtual Walk+Turn thumbstick in normalized `[-1, 1]` axes:
    /// `forward > 0` walks forward (`+vx`), `turnLeft > 0` turns left (`+vyaw`).
    func updateDriveStick(forward: Double, turnLeft: Double) {
        if !canDrive || isDrivingInputInhibited {
            if stickForward != 0 || stickTurnLeft != 0 {
                stickForward = 0
                stickTurnLeft = 0
                pushCombinedMove()
            }
            return
        }
        stickForward = max(-1, min(1, forward))
        stickTurnLeft = max(-1, min(1, turnLeft))
        pushCombinedMove()
    }

    /// Updates turn rocker in normalized `[-1, 1]` (`yawLeft > 0` turns left `+vyaw`).
    func updateTurnRocker(yawLeft: Double) {
        if !canDrive || isDrivingInputInhibited {
            if turnYawLeft != 0 {
                turnYawLeft = 0
                pushCombinedMove()
            }
            return
        }
        turnYawLeft = max(-1, min(1, yawLeft))
        pushCombinedMove()
    }

    /// Updates side-walk rocker in normalized `[-1, 1]` (`strafeLeft > 0` side-walks left `+vy`).
    func updateStrafeRocker(strafeLeft: Double) {
        if !canDrive || isDrivingInputInhibited {
            if self.strafeLeft != 0 {
                self.strafeLeft = 0
                pushCombinedMove()
            }
            return
        }
        self.strafeLeft = max(-1, min(1, strafeLeft))
        pushCombinedMove()
    }

    func setLook(y: Double, z: Double) {
        guard canLook, !isDrivingInputInhibited else { return }
        activeSession?.setLook(y: y, z: z)
    }

    func stopLook() {
        liveSession?.stopLook()
        demoSession?.stopLook()
    }

    func lookCenter() {
        guard canLook, !isDrivingInputInhibited else { return }
        QuackHaptics.light()
        activeSession?.lookCenter()
    }

    func isActionBlockedBySlotGuard(_ action: CockpitAction) -> Bool {
        guard slotGuardActive else { return false }
        let layout = layoutCockpitState
        switch action {
        case .stopMoving:
            return false
        case .relax:
            // Protect against tapping Relax right after tapping Init in U2 -> U3; never guard safety states.
            return layout == .initializing
        case .shutdown:
            // Protect against tapping Shut Down right after Relax transitions into U2 Limp.
            if case .limp = layout {
                return true
            }
            return false
        case .sit, .hold:
            if case .walking = layout {
                return true
            }
            return false
        default:
            return false
        }
    }

    func requestAction(_ action: CockpitAction) async {
        if action == .stopMoving {
            await emergencyStop()
            return
        }
        guard !isActionBlockedBySlotGuard(action) else { return }

        if let currentInFlight = inFlightAction {
            // Emergency relax and safety-state holds/cancels bypass unrelated in-flight locks.
            let isUrgentOverride = action == .relax || cockpitState.isSafetyOverrideState
            if currentInFlight == action || !isUrgentOverride {
                return
            }
        }

        switch action {
        case .initMotors:
            pendingConfirmation = .initMotors

        case .walk:
            pendingConfirmation = .startWalk(hotTempC: hotServoTempForConfirmation)

        case .standFromSeat:
            pendingConfirmation = .standFromHeldSeat(hotTempC: hotServoTempForConfirmation)

        case .sit:
            if !didConfirmSitThisSession {
                pendingConfirmation = .sitExperimental
            } else {
                await dispatchAction(.sit)
            }

        case .relax:
            QuackHaptics.warning()
            if canSafeRest {
                pendingConfirmation = .relaxOrRest(isSeated: cockpitState == .seated)
            } else if canShutdownFromRelaxMenu {
                pendingConfirmation = .relaxOrShutdown
            } else {
                pendingConfirmation = .relaxDirect
            }

        case .rest:
            guard canSafeRest else {
                QuackHaptics.warning()
                activeAlertMessage = "Safe rest is unavailable in the current robot state."
                return
            }
            await dispatchAction(.rest)

        case .shutdown:
            QuackHaptics.warning()
            guard let mode = shutdownConfirmationMode else {
                activeAlertMessage = cockpitState == .pickedUp
                    ? "Set the robot down or tap Relax first before shutting down."
                    : "Robot shutdown is unavailable in the current state."
                return
            }
            pendingConfirmation = .shutdown(mode: mode)

        case .hold, .standUp, .cancelRecovery, .stopSkill:
            await dispatchAction(action)

        case .stopMoving:
            await emergencyStop()
        }
    }

    func confirmDialogAction(bound: BoundCockpitConfirmation? = nil) async {
        let token = bound ?? pendingBoundConfirmation
        guard let token else { return }
        await confirmBound(token)
    }

    func confirm(_ confirmation: CockpitConfirmation) async {
        if let bound = pendingBoundConfirmation, bound.confirmation == confirmation {
            await confirmBound(bound)
            return
        }
        let synthetic = BoundCockpitConfirmation(
            id: UUID(),
            sessionGeneration: sessionSelectionGeneration,
            robotId: currentRobotId,
            confirmation: confirmation
        )
        await confirmBound(synthetic)
    }

    private func confirmBound(_ bound: BoundCockpitConfirmation) async {
        if pendingBoundConfirmation?.id == bound.id {
            pendingBoundConfirmation = nil
        } else {
            pendingBoundConfirmation = nil
        }
        guard isBoundConfirmationValid(bound) else { return }

        switch bound.confirmation {
        case .initMotors:
            await dispatchAction(.initMotors)
        case .startWalk:
            await dispatchAction(.walk)
        case .standFromHeldSeat:
            await dispatchAction(.standFromSeat)
        case .sitExperimental:
            didConfirmSitThisSession = true
            await dispatchAction(.sit)
        case .relaxDirect, .relaxOrShutdown, .relaxOrRest:
            await dispatchAction(.relax)
        case .shutdown:
            await dispatchAction(.shutdown)
        }
    }

    private func isBoundConfirmationValid(_ bound: BoundCockpitConfirmation) -> Bool {
        guard bound.sessionGeneration == sessionSelectionGeneration,
              bound.robotId == currentRobotId else {
            return false
        }
        return isConfirmationValidForCurrentState(bound.confirmation)
    }

    private func isConfirmationValidForCurrentState(_ confirmation: CockpitConfirmation) -> Bool {
        switch confirmation {
        case .initMotors:
            if case .limp = cockpitState { return true }
            return false
        case .startWalk:
            return cockpitState == .readyHome(hasPolicy: true)
        case .standFromHeldSeat:
            return cockpitState == .readySeated(hasPolicy: true)
        case .sitExperimental:
            return layoutCockpitState == .walking(hasSitstand: true)
        case .relaxDirect, .relaxOrShutdown, .relaxOrRest:
            switch cockpitState {
            case .offline, .syncing, .limp:
                return false
            case .hardwareBlocked(_, let homed):
                return homed
            default:
                return true
            }
        case .shutdown(let mode):
            return shutdownConfirmationMode == mode
        }
    }

    func confirmRelaxNow(bound: BoundCockpitConfirmation? = nil) async {
        let token = bound ?? pendingBoundConfirmation
        pendingBoundConfirmation = nil
        if let token {
            guard isBoundConfirmationValid(token) else { return }
        } else {
            guard isConfirmationValidForCurrentState(.relaxDirect) else { return }
        }
        await dispatchAction(.relax)
    }

    func confirmRestAndRelax(bound: BoundCockpitConfirmation? = nil) async {
        let token = bound ?? pendingBoundConfirmation
        let isStillSafe = canSafeRest && (token.map { isBoundConfirmationValid($0) } ?? true)
        pendingBoundConfirmation = nil
        guard isStillSafe else {
            QuackHaptics.warning()
            activeAlertMessage = "Safe rest is no longer available in the current robot state."
            return
        }
        await dispatchAction(.rest)
    }

    func cancelPendingConfirmation() {
        pendingBoundConfirmation = nil
    }

    func emergencyStop() async {
        QuackHaptics.heavy()
        stopAllMotion()
        await activeSession?.emergencyStop()
    }

    func playQuack() async {
        guard canShowQuack else { return }
        QuackHaptics.light()
        await activeSession?.playQuack()
    }

    @discardableResult
    func triggerKick(_ side: KickSide) async -> IntentResult {
        guard canShowKicks, availableKickSides.contains(side), let session = activeSession else {
            return IntentResult(accepted: false, reason: "Kick is unavailable in the current robot state.")
        }
        if isDrivingInputInhibited {
            if let currentEmotion = activeEmotionName {
                showEmotionStatusNote("\(MicroduckEmotions.displayLabel(for: currentEmotion)) is still playing")
            } else if let currentKick = displayedActiveKickSide {
                showEmotionStatusNote("\(currentKick.activeBannerText)...")
            } else {
                showEmotionStatusNote("Another action is starting")
            }
            return IntentResult(accepted: false, reason: "Another action is already playing.")
        }

        // Reserve synchronously on MainActor before awaiting transport.
        let reservationId = UUID()
        let generation = actionSessionGeneration
        activeActionReservationId = reservationId
        activeKickReservationSide = side
        stopAllMotion()
        QuackHaptics.light()

        let result = await session.triggerKick(side)
        reconcileCockpitState()

        guard actionSessionGeneration == generation, activeActionReservationId == reservationId else {
            return result
        }
        activeActionReservationId = nil

        if result.accepted {
            startKickDebounceTimer()
        } else {
            clearKickReservation()
            QuackHaptics.error()
            activeAlertMessage = result.reason ?? "The robot refused \(side.fullLabel)."
        }
        return result
    }

    @discardableResult
    func triggerEmotion(_ name: String) async -> IntentResult {
        guard canTriggerEmotions, availableEmotions.contains(name), let session = activeSession else {
            return IntentResult(accepted: false, reason: "Emotions are unavailable in the current robot state.")
        }
        if isDrivingInputInhibited {
            if let current = activeEmotionName {
                showEmotionStatusNote("\(MicroduckEmotions.displayLabel(for: current)) is still playing")
            } else if let kickSide = displayedActiveKickSide {
                showEmotionStatusNote("\(kickSide.activeBannerText)...")
            } else {
                showEmotionStatusNote("Another action is starting")
            }
            return IntentResult(accepted: false, reason: "Another action is already playing.")
        }

        // Reserve synchronously on MainActor before awaiting transport.
        let reservationId = UUID()
        let generation = actionSessionGeneration
        activeActionReservationId = reservationId
        pendingEmotionReservationName = name
        stopAllMotion()
        QuackHaptics.light()

        let result = await session.triggerEmotion(name)
        reconcileCockpitState()

        guard actionSessionGeneration == generation, activeActionReservationId == reservationId else {
            return result
        }
        activeActionReservationId = nil
        pendingEmotionReservationName = nil

        if result.accepted {
            if Self.allowsActiveEmotion(for: cockpitState) {
                let knownDuration = MicroduckEmotions.knownDurationSeconds(for: name)
                startActiveEmotionTimer(
                    name: name,
                    duration: knownDuration ?? 2.5,
                    durationKnown: knownDuration != nil
                )
            }
        } else {
            QuackHaptics.error()
            activeAlertMessage = result.reason ?? "The robot refused that emotion."
        }
        return result
    }

    func stopAllMotion() {
        inputResetGeneration &+= 1
        stickForward = 0
        stickTurnLeft = 0
        strafeLeft = 0
        turnYawLeft = 0
        activeSession?.setMove(vx: 0, vy: 0, vyaw: 0)
        stopLook()
    }

    func handleScenePhaseChange(_ newPhase: ScenePhase) {
        if newPhase != .active {
            stopAllMotion()
            Task { @MainActor in
                await self.activeSession?.emergencyStop()
            }
        } else if let live = liveSession, !isConnected, phase != .configuringWifi {
            Task { @MainActor in
                await live.nudgeReconnectOnForeground()
            }
        }
    }

    // MARK: - State Machine Reconciliation & Timers

    func reconcileCockpitState() {
        let currentPhase = phase
        let health = telemetry.health
        let policies = telemetry.policies
        let robotState = telemetry.robotState

        if !currentPhase.isConnected {
            resetCockpitLatches()
        } else if health == nil || policies == nil || robotState == nil {
            // Reconnecting or initial sync: clear previous policy edge so already-seated ducks skip U6a.
            lastObservedPolicy = nil
        } else if let robotState {
            let newPolicy = robotState.policy
            let prevPolicy = lastObservedPolicy
            let fallen = robotState.safety.fallen
            let pickedUp = robotState.safety.picked_up

            if !fallen {
                disarmedWhileFallen = false
            }

            if newPolicy != "homing" {
                if prevPolicy == "homing" && newPolicy == "held" && !suppressNextPostHomingLatch && policies?.homed != true {
                    startPostHomingLatch()
                }
                suppressNextPostHomingLatch = false
            }

            if policies?.homed == true || (newPolicy != "held" && newPolicy != "homing") {
                clearPostHomingLatch()
            }

            if (policies?.homed == false && newPolicy == "held") || fallen {
                clearRestingPending()
            }

            if isAutoRising {
                if newPolicy == "sit" || newPolicy == "rise" {
                    autoRiseSawDrivingPolicy = true
                }
                if newPolicy == "walk" || newPolicy == "stand" || fallen || (autoRiseSawDrivingPolicy && newPolicy == "held") {
                    clearAutoRising()
                }
            }

            if let prevPolicy,
               prevPolicy != "sit",
               newPolicy == "sit",
               !isRestingPending,
               !isAutoRising,
               !fallen,
               !pickedUp {
                startSitSettleTimer()
            }

            if newPolicy != "sit" || fallen || pickedUp || isRestingPending || isAutoRising {
                clearSitSettling()
            }

            lastObservedPolicy = newPolicy
        }

        let resolved = computeCockpitState()
        let layoutResolved = resolved.layoutProjected(hasSitstand: telemetry.hasSitstand)
        let stale = telemetry.isRobotStateStale

        if !Self.allowsActiveKick(for: resolved) {
            clearKickReservation()
        }

        if resolved != lastResolvedCockpitState {
            lastResolvedCockpitState = resolved

            if !Self.allowsActiveEmotion(for: resolved) {
                clearActiveEmotion()
                clearEmotionStatusNote()
            }
        }

        if layoutResolved != lastResolvedLayoutCockpitState {
            let previousLayout = lastResolvedLayoutCockpitState
            lastResolvedLayoutCockpitState = layoutResolved

            pendingBoundConfirmation = nil

            if let startState = inFlightStartState, layoutResolved != startState {
                clearInFlightAction()
            }

            if layoutResolved.isSafetyOrFaultState || layoutResolved == .offline || layoutResolved == .syncing {
                clearSlotGuard()
            } else if shouldArmSlotGuard(from: previousLayout, to: layoutResolved) {
                armSlotGuard()
            }

            emitTransitionHaptic(from: previousLayout, to: layoutResolved)
        }

        if (!Self.canDrive(for: layoutResolved) || stale || isDrivingInputInhibited)
            && hasActiveDriveInput {
            stopAllMotion()
        }
        if !Self.canLook(for: layoutResolved) || stale {
            stopLook()
        }

        syncVetbookFromActiveSession()
    }

    private func computeCockpitState() -> CockpitState {
        CockpitStateResolver.resolve(
            phase: phase,
            health: telemetry.health,
            policies: telemetry.policies,
            subscribeAck: telemetry.subscribeAck,
            robotState: telemetry.robotState,
            awaitingPostHomingPolicies: awaitingPostHomingPolicies,
            isSitSettling: isSitSettling,
            isAutoRising: isAutoRising,
            isRestingPending: isRestingPending,
            isShutdownPending: isShutdownPending,
            disarmedWhileFallen: disarmedWhileFallen
        )
    }

    private static func canDrive(for state: CockpitState) -> Bool {
        if case .walking = state { return true }
        return false
    }

    private static func canLook(for state: CockpitState) -> Bool {
        switch state {
        case .walking, .seated:
            return true
        default:
            return false
        }
    }

    private static func allowsActiveKick(for state: CockpitState) -> Bool {
        if state.isRunningKick { return true }
        if case .walking = state { return true }
        return false
    }

    private static func allowsActiveEmotion(for state: CockpitState) -> Bool {
        switch state {
        case .walking, .sittingDown, .seated:
            return true
        default:
            return false
        }
    }

    private var hotServoTempForConfirmation: Double? {
        guard let motors = telemetry.health?.motors, motors.isHot else {
            return nil
        }
        return motors.max_c
    }

    private func dispatchAction(_ action: CockpitAction) async {
        guard let session = activeSession else { return }
        let startState = cockpitState
        startInFlightLock(for: action, startState: startState)
        QuackHaptics.medium()

        let result: IntentResult
        switch action {
        case .initMotors:
            let wasFallen = telemetry.robotState?.safety.fallen ?? false
            if wasFallen {
                disarmedWhileFallen = true
            }
            result = await session.sendInit()
            if !result.accepted && wasFallen {
                disarmedWhileFallen = false
            }

        case .walk:
            result = await session.setPolicyEnabled(true)

        case .standFromSeat:
            startAutoRiseTimer()
            result = await session.setPolicyEnabled(true)
            if !result.accepted {
                clearAutoRising()
            }

        case .hold, .cancelRecovery, .stopSkill:
            let wasFallen = telemetry.robotState?.safety.fallen ?? false
            clearAutoRising()
            clearSitSettling()
            if wasFallen && (action == .hold || action == .cancelRecovery) {
                disarmedWhileFallen = true
            }
            result = await session.setPolicyEnabled(false)
            if !result.accepted && wasFallen && (action == .hold || action == .cancelRecovery) {
                disarmedWhileFallen = false
            }

        case .sit, .standUp:
            result = await session.sendSitToggle()

        case .relax:
            if case .initializing = startState {
                suppressNextPostHomingLatch = true
            }
            clearPostHomingLatch()
            clearAutoRising()
            clearSitSettling()
            result = await session.sendRelax()

        case .rest:
            if case .initializing = startState {
                suppressNextPostHomingLatch = true
            }
            clearPostHomingLatch()
            clearAutoRising()
            clearSitSettling()
            startRestPendingTimer()
            result = await session.sendRest()
            if !result.accepted {
                clearRestingPending()
            }

        case .shutdown:
            stopAllMotion()
            clearPostHomingLatch()
            clearAutoRising()
            clearSitSettling()
            clearRestingPending()
            startShutdownPendingTimer()
            result = await session.sendShutdown()
            if !result.accepted {
                clearShutdownPending()
            }

        case .stopMoving:
            clearInFlightAction()
            await emergencyStop()
            return
        }

        reconcileCockpitState()

        if !result.accepted {
            clearInFlightAction()
            QuackHaptics.error()
            activeAlertMessage = result.reason ?? "The robot refused that action."
        } else if cockpitState != startState {
            clearInFlightAction()
        }
    }

    private func startInFlightLock(for action: CockpitAction, startState: CockpitState) {
        inFlightTask?.cancel()
        inFlightAction = action
        inFlightStartState = startState
        let timeoutNs: UInt64 = (action == .standUp) ? 1_200_000_000 : 1_500_000_000
        inFlightTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: timeoutNs)
            guard let self, !Task.isCancelled else { return }
            self.clearInFlightAction()
        }
    }

    private func clearInFlightAction() {
        inFlightTask?.cancel()
        inFlightTask = nil
        inFlightAction = nil
        inFlightStartState = nil
    }

    private func shouldArmSlotGuard(from previous: CockpitState, to next: CockpitState) -> Bool {
        switch (previous, next) {
        case (.limp, .initializing):
            return true
        case (.readyHome, .walking),
             (.readySeated, .walking),
             (.rising, .walking),
             (.seated, .walking):
            return true
        case (.initializing, .limp),
             (.calibratingImu, .limp),
             (.readyHome, .limp),
             (.readySeated, .limp),
             (.walking, .limp),
             (.sittingDown, .limp),
             (.seated, .limp),
             (.rising, .limp),
             (.runningSkill, .limp),
             (.pickedUp, .limp),
             (.fallenRecovering, .limp),
             (.fallenParked, .limp),
             (.resting, .limp):
            return true
        default:
            return false
        }
    }

    private func armSlotGuard() {
        slotGuardTask?.cancel()
        slotGuardActive = true
        slotGuardTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self, !Task.isCancelled else { return }
            self.slotGuardActive = false
            self.slotGuardTask = nil
        }
    }

    private func clearSlotGuard() {
        slotGuardTask?.cancel()
        slotGuardTask = nil
        slotGuardActive = false
    }

    private func startPostHomingLatch() {
        postHomingTask?.cancel()
        awaitingPostHomingPolicies = true
        postHomingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.awaitingPostHomingPolicies = false
            self.postHomingTask = nil
            self.reconcileCockpitState()
        }
    }

    private func clearPostHomingLatch() {
        postHomingTask?.cancel()
        postHomingTask = nil
        awaitingPostHomingPolicies = false
    }

    private func startSitSettleTimer() {
        sitSettleTask?.cancel()
        isSitSettling = true
        sitSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self, !Task.isCancelled else { return }
            self.isSitSettling = false
            self.sitSettleTask = nil
            self.reconcileCockpitState()
        }
    }

    private func clearSitSettling() {
        sitSettleTask?.cancel()
        sitSettleTask = nil
        isSitSettling = false
    }

    private func startAutoRiseTimer() {
        autoRiseTask?.cancel()
        isAutoRising = true
        autoRiseSawDrivingPolicy = false
        autoRiseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.isAutoRising = false
            self.autoRiseSawDrivingPolicy = false
            self.autoRiseTask = nil
            self.reconcileCockpitState()
        }
    }

    private func clearAutoRising() {
        autoRiseTask?.cancel()
        autoRiseTask = nil
        isAutoRising = false
        autoRiseSawDrivingPolicy = false
    }

    private func startRestPendingTimer() {
        restPendingTask?.cancel()
        isRestingPending = true
        restPendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.isRestingPending = false
            self.restPendingTask = nil
            self.reconcileCockpitState()
        }
    }

    private func clearRestingPending() {
        restPendingTask?.cancel()
        restPendingTask = nil
        isRestingPending = false
    }

    private func startShutdownPendingTimer() {
        shutdownPendingTask?.cancel()
        isShutdownPending = true
        shutdownPendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 18_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.isShutdownPending = false
            self.shutdownPendingTask = nil
            self.reconcileCockpitState()
        }
    }

    private func clearShutdownPending() {
        shutdownPendingTask?.cancel()
        shutdownPendingTask = nil
        isShutdownPending = false
    }

    private func startKickDebounceTimer() {
        kickDebounceTask?.cancel()
        let generation = actionSessionGeneration
        kickDebounceTask = Task { @MainActor [weak self] in
            let ns = UInt64(MicroduckKicks.durationSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: ns)
            guard let self, !Task.isCancelled, self.actionSessionGeneration == generation else { return }
            self.activeKickReservationSide = nil
            self.kickDebounceTask = nil
        }
    }

    private func clearKickReservation() {
        kickDebounceTask?.cancel()
        kickDebounceTask = nil
        activeKickReservationSide = nil
    }

    private func startActiveEmotionTimer(name: String, duration: TimeInterval, durationKnown: Bool) {
        activeEmotionTask?.cancel()
        activeEmotionName = name
        activeEmotionDurationKnown = durationKnown
        activeEmotionEndsAt = Date().addingTimeInterval(duration)
        let durationNs = UInt64(max(0.1, duration) * 1_000_000_000)
        activeEmotionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard let self, !Task.isCancelled else { return }
            self.activeEmotionName = nil
            self.activeEmotionDurationKnown = false
            self.activeEmotionEndsAt = nil
            self.activeEmotionTask = nil
        }
    }

    private func clearActiveEmotion() {
        activeEmotionTask?.cancel()
        activeEmotionTask = nil
        activeEmotionName = nil
        activeEmotionDurationKnown = false
        activeEmotionEndsAt = nil
    }

    private func showEmotionStatusNote(_ note: String) {
        emotionNoteTask?.cancel()
        emotionStatusNote = note
        emotionNoteTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled else { return }
            self.emotionStatusNote = nil
            self.emotionNoteTask = nil
        }
    }

    private func clearEmotionStatusNote() {
        emotionNoteTask?.cancel()
        emotionNoteTask = nil
        emotionStatusNote = nil
    }

    private func resetCockpitLatches() {
        actionSessionGeneration &+= 1
        activeActionReservationId = nil
        pendingEmotionReservationName = nil
        clearKickReservation()
        clearPostHomingLatch()
        clearSitSettling()
        clearAutoRising()
        clearRestingPending()
        clearShutdownPending()
        clearInFlightAction()
        clearSlotGuard()
        clearActiveEmotion()
        clearEmotionStatusNote()
        disarmedWhileFallen = false
        suppressNextPostHomingLatch = false
        lastObservedPolicy = nil
        pendingBoundConfirmation = nil
        if !phase.isConnected {
            didConfirmSitThisSession = false
        }
    }

    private func emitTransitionHaptic(from previous: CockpitState, to next: CockpitState) {
        switch (previous, next) {
        case (.initializing, .readyHome),
             (.initializing, .readySeated),
             (.calibratingImu, .readyHome),
             (.calibratingImu, .readySeated),
             (.sittingDown, .seated),
             (.rising, .walking):
            QuackHaptics.success()

        case (_, .pickedUp):
            QuackHaptics.warning()

        case (_, .hardwareBlocked),
             (_, .fallenRecovering),
             (_, .fallenParked):
            QuackHaptics.error()

        default:
            break
        }
    }

    // MARK: - Private helpers

    private func pushCombinedMove() {
        let maxLinear = activeMaxLinearSpeed
        let vx = stickForward * maxLinear
        let vy = strafeLeft * maxLinear
        let vyaw = combinedYawNormalized * LiveRobotSession.maxAngularSpeed
        activeSession?.setMove(vx: vx, vy: vy, vyaw: vyaw)
    }

    private func mostRecentConnectedDuck(in ducks: [PairedDuck]) -> PairedDuck? {
        ducks
            .filter { $0.lastConnectedAt != nil }
            .max { ($0.lastConnectedAt ?? .distantPast) < ($1.lastConnectedAt ?? .distantPast) }
    }

    private func stopActiveLiveSessionIfAny() async {
        if let live = liveSession {
            let liveId = live.currentRobotId
            live.onStateUpdated = nil
            await live.disconnect()
            liveSession = nil
            if let liveId {
                vetbookSessionBaselineByRobotId.removeValue(forKey: liveId)
            }
        }
    }

    private func stopDemoModeIfAny() async {
        if let demo = demoSession {
            let demoId = demo.currentRobotId ?? "demo-duck"
            demo.onStateUpdated = nil
            await demo.disconnect()
            demoSession = nil
            vetbookSessionBaselineByRobotId.removeValue(forKey: demoId)
        }
    }
}

private extension CockpitState {
    var isSafetyOverrideState: Bool {
        switch self {
        case .pickedUp, .fallenRecovering, .fallenParked, .resting, .shuttingDown:
            return true
        default:
            return false
        }
    }

    var isSafetyOrFaultState: Bool {
        switch self {
        case .hardwareBlocked, .pickedUp, .fallenRecovering, .fallenParked, .resting, .shuttingDown:
            return true
        default:
            return false
        }
    }
}
