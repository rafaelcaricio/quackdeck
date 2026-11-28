import SceneKit
import XCTest
@testable import QuackDeck

final class VetbookTests: XCTestCase {
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    // MARK: - Decoding & Schema Compatibility

    func testFullVetbookRoundTripAndRepair() throws {
        let json = """
        {
          "schema": 1,
          "opened": 1730000000,
          "life": {
            "powered_s": 36000,
            "torqued_s": 18000,
            "walking_s": 7200,
            "standing_s": 9000,
            "sitting_s": 3600,
            "in_hands_s": 1800,
            "fallen_s": 600,
            "distance_m": 1500.5,
            "turned_rad": 62.83,
            "boots": 12,
            "falls": 4,
            "soft_landings": 3,
            "pickups": 19,
            "pets": 11,
            "skills": { "laugh": 5 },
            "bus_drops": 2,
            "missed_ticks": 1,
            "hottest_motor_c": 61.5,
            "hottest_cpu_c": 66.0,
            "lowest_volts": 10.4,
            "highest_volts": 12.5,
            "tallies": {
              "sounds": 44,
              "since_charge_s": 1200,
              "laser_m2": 9999
            },
            "highs": { "top_speed_mps": 0.35 },
            "lows": { "closest_mm": 25 }
          },
          "motors": [
            {
              "id": 23,
              "joint": "left_knee",
              "installed": 1720000000,
              "wear": {
                "torqued_s": 7200,
                "travel_rad": 62.831853,
                "charge_as": 3600,
                "hottest_c": 71.2,
                "hot_s": 45,
                "trips": { "voltage": 9, "overheat": 1, "overload": 2 }
              },
              "identity": { "model": 2915, "firmware": 46 },
              "retired": [
                {
                  "installed": 1710000000,
                  "removed": 1720000000,
                  "wear": { "torqued_s": 14400 },
                  "identity": { "model": 2915, "firmware": 42 }
                }
              ]
            }
          ],
          "events": [
            { "at": 0, "kind": "opened", "text": "the vet book was opened" },
            { "at": 1730001000, "kind": "note", "text": "tightened horn" }
          ],
          "last_boot_id": "b1",
          "last_version": "v0.23.0",
          "last_volts": 11.8
        }
        """

        let decoded = try decoder.decode(Vetbook.self, from: Data(json.utf8))
        let repaired = decoded.repaired()

        XCTAssertEqual(repaired.motors.count, 15)
        let knee = repaired.motor(forId: 23)
        XCTAssertEqual(knee?.joint, "left_knee")
        // Legacy `voltage` trip must be ignored per protocol rules.
        XCTAssertEqual(knee?.wear.trips.total, 3)
        XCTAssertEqual(knee?.retired.count, 1)

        // Internal bookkeeping keys (`since_charge_s`, `laser_m2`) must never appear in visible records.
        let records = VetbookAnalytics.visibleRecords(from: repaired)
        XCTAssertFalse(records.contains(where: { $0.id == "since_charge_s" || $0.id == "laser_m2" }))
        XCTAssertTrue(records.contains(where: { $0.id == VetbookKey.topSpeedMps }))

        let reencoded = try encoder.encode(repaired)
        let roundTrip = try decoder.decode(Vetbook.self, from: reencoded)
        XCTAssertEqual(roundTrip, repaired)
    }

    func testLegacyMinimalBookLoadsAndRepairsAll15Joints() throws {
        let minimal = #"{"opened":5,"life":{"powered_s":12.5}}"#
        let book = try decoder.decode(Vetbook.self, from: Data(minimal.utf8)).repaired()

        XCTAssertEqual(book.schema, Vetbook.currentSchema)
        XCTAssertEqual(book.life.powered_s, 12.5, accuracy: 0.001)
        XCTAssertEqual(book.motors.count, 15)
        XCTAssertEqual(VetbookAnalytics.formatDate(book.opened), "Date unset")
        XCTAssertNil(VetbookAnalytics.starSign(opened: book.opened))
        XCTAssertEqual(VetbookAnalytics.formatPackVoltage(book.life.lowest_volts), "—")
    }

    // MARK: - Analytics & Bionic X-Ray Diagnostics

    func testMoodPriorityOrdering() {
        var book = Vetbook(opened: 1_730_000_000).repaired()
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "egg")

        book.life.powered_s = 7200
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "healthy")

        book.life.distance_m = 12_000
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "globetrotter")

        book.life.walking_s = 7200
        book.life.falls = 10 // > 2 falls/hour beats globetrotter
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "clumsy")

        book.motors[0].retired = [VetbookRetiredServo(), VetbookRetiredServo(), VetbookRetiredServo()]
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "bionic")

        book.motors[1].wear.hot_s = 12
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "hot")

        book.motors[2].wear.trips.overload = 1
        XCTAssertEqual(VetbookAnalytics.mood(for: book).key, "vet")
    }

    func testAll27BadgesDefinedAndEvaluated() {
        let emptyBook = Vetbook().repaired()
        let emptyBadges = VetbookAnalytics.badges(for: emptyBook)
        XCTAssertEqual(emptyBadges.count, 27)
        XCTAssertTrue(emptyBadges.allSatisfy { !$0.isUnlocked })

        var hero = Vetbook(opened: 1_730_000_000).repaired()
        hero.life.powered_s = 200 * 3600
        hero.life.distance_m = 45_000
        hero.life.falls = 120
        hero.life.soft_landings = 25
        hero.life.pickups = 110
        hero.life.pets = 60
        hero.life.songs = 12
        hero.life.turned_rad = 1050 * 2 * .pi
        hero.life.updates = 11
        hero.life.tallies = [
            VetbookKey.flashlightS: 4000,
            VetbookKey.photos: 150,
            VetbookKey.videoS: 40_000,
            VetbookKey.surfaceM2: 600,
            VetbookKey.upsideDownS: 700,
            VetbookKey.sounds: 600,
            VetbookKey.beakFlaps: 1200,
            VetbookKey.gaitChanges: 6,
            VetbookKey.throttledS: 650
        ]
        hero.life.highs = [
            VetbookKey.topSpeedMps: 0.45,
            VetbookKey.walkStreakM: 120,
            VetbookKey.tiltSurvivedDeg: 50,
            VetbookKey.spinDps: 800,
            VetbookKey.peakCurrentA: 1.4,
            VetbookKey.onOneChargeS: 8000
        ]
        hero.life.lows = [VetbookKey.closestMm: 22]
        hero.motors[0].retired = [VetbookRetiredServo()]

        let earned = VetbookAnalytics.badges(for: hero)
        // `first_steps` intentionally excludes >= 42,195 m marathons matching upstream traits.py (so 26 active simultaneously).
        XCTAssertEqual(earned.filter(\.isUnlocked).count, 26)
        XCTAssertFalse(earned.first(where: { $0.key == "first_steps" })?.isUnlocked ?? true)
        XCTAssertTrue(earned.first(where: { $0.key == "marathon" })?.isUnlocked ?? false)
    }

    func testSwapSafeAvgMaAndSessionDeltaClampOnSwap() {
        var baseline = Vetbook().repaired()
        var current = baseline

        // Simulate left_knee (id 23) drawing 500 mA for 10h, right_knee (id 13) drawing 500 mA for 20h
        if let lIdx = current.motors.firstIndex(where: { $0.id == 23 }),
           let rIdx = current.motors.firstIndex(where: { $0.id == 13 }) {
            current.motors[lIdx].installed = 1_735_000_000
            current.motors[lIdx].wear = VetbookWear(torqued_s: 36_000, travel_rad: 100, charge_as: 18_000) // 500 mA avg, 5 Ah
            current.motors[rIdx].wear = VetbookWear(torqued_s: 72_000, travel_rad: 200, charge_as: 36_000) // 500 mA avg, 10 Ah

            // Simulate baseline having higher raw torque on old servo before swap
            baseline.motors[lIdx].installed = 1_710_000_000
            baseline.motors[lIdx].wear = VetbookWear(torqued_s: 50_000, travel_rad: 500, charge_as: 25_000)
        }

        let avgPairs = VetbookAnalytics.bilateralPairs(in: current, mode: .swapSafeAvgMa)
        let rawPairs = VetbookAnalytics.bilateralPairs(in: current, mode: .rawWorkAh)
        let avgKnee = avgPairs.first(where: { $0.key == "knee" })!
        let rawKnee = rawPairs.first(where: { $0.key == "knee" })!

        XCTAssertEqual(avgKnee.skewPercent, 0, accuracy: 0.1)
        XCTAssertEqual(rawKnee.skewPercent, 50, accuracy: 0.1)

        // Because left_knee `installed` timestamp changed (servo swap), delta preserves the new servo's fresh wear cleanly.
        let delta = VetbookAnalytics.sessionDelta(current: current, baseline: baseline)
        XCTAssertEqual(delta.motor(forId: 23)?.wear.torqued_s ?? 0, 36_000, accuracy: 0.01)
    }

    // MARK: - Disk Cache, Pending Notes & Forget Duck

    @MainActor
    func testCacheStorePendingNotesAndForgetDuckCleanup() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quackdeck-vetbook-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = VetbookCacheStore(baseDirectory: tempDir)
        let book = Vetbook(opened: 1_730_000_000).repaired()
        try store.saveBook(book, robotId: "duck-alpha", duckName: "Phoebe")

        let pending = PendingVetbookNote(text: "Checked feet offline")
        try store.enqueuePendingNote(robotId: "duck-alpha", duckName: "Phoebe", note: pending)

        let loaded = store.load(robotId: "duck-alpha")
        XCTAssertEqual(loaded?.duckName, "Phoebe")
        XCTAssertEqual(loaded?.pendingNotes.count, 1)
        XCTAssertEqual(loaded?.pendingNotes.first?.text, "Checked feet offline")

        let vault = RobotVault(
            keychainService: "com.caricio.quackdeck.tests.\(UUID().uuidString)",
            defaultsKey: "com.caricio.quackdeck.tests.ducks.\(UUID().uuidString)"
        )
        let duck = PairedDuck(robotId: "duck-alpha", name: "Phoebe")
        try vault.save(duck: duck, pskHex: String(repeating: "a", count: 64))

        let appState = AppState(vault: vault, vetbookCacheStore: store)
        XCTAssertTrue(appState.hasCachedOrLiveVetbook(for: "duck-alpha"))

        try appState.forgetDuck(duck)
        XCTAssertNil(store.load(robotId: "duck-alpha"))
        XCTAssertFalse(appState.hasCachedOrLiveVetbook(for: "duck-alpha"))
    }

    func testCollidingSanitizedIdsRemainIsolatedInCache() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quackdeck-vetbook-collide-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = VetbookCacheStore(baseDirectory: tempDir)
        var bookA = Vetbook(opened: 1_730_000_000).repaired()
        bookA.life.distance_m = 111
        var bookB = Vetbook(opened: 1_730_000_000).repaired()
        bookB.life.distance_m = 222

        try store.saveBook(bookA, robotId: "duck.a", duckName: "Dot Duck")
        try store.saveBook(bookB, robotId: "duck_a", duckName: "Under Duck")
        try store.enqueuePendingNote(robotId: "duck.a", duckName: "Dot Duck", note: PendingVetbookNote(text: "Note for dot"))
        try store.enqueuePendingNote(robotId: "duck_a", duckName: "Under Duck", note: PendingVetbookNote(text: "Note for under"))

        let loadedA = try XCTUnwrap(store.load(robotId: "duck.a"))
        let loadedB = try XCTUnwrap(store.load(robotId: "duck_a"))
        XCTAssertEqual(loadedA.book.life.distance_m, 111, accuracy: 0.01)
        XCTAssertEqual(loadedB.book.life.distance_m, 222, accuracy: 0.01)
        XCTAssertEqual(loadedA.pendingNotes.map(\.text), ["Note for dot"])
        XCTAssertEqual(loadedB.pendingNotes.map(\.text), ["Note for under"])

        store.delete(robotId: "duck.a")
        XCTAssertNil(store.load(robotId: "duck.a"))
        XCTAssertNotNil(store.load(robotId: "duck_a"))
    }

    func testRepairedDeduplicatesJointIdsAndSessionClearsExtrema() {
        var dupBook = Vetbook(
            life: VetbookLife(
                hottest_motor_c: 68.0,
                hottest_cpu_c: 72.0,
                lowest_volts: 10.1,
                highest_volts: 12.6,
                highs: [VetbookKey.topSpeedMps: 0.42],
                lows: [VetbookKey.closestMm: 18]
            ),
            motors: [
                VetbookMotorRecord(id: 23, joint: "left_knee", wear: VetbookWear(hottest_c: 68.0)),
                VetbookMotorRecord(id: 23, joint: "left_knee", wear: VetbookWear(hottest_c: 40.0)),
                VetbookMotorRecord(id: 99, joint: "extra_servo"),
                VetbookMotorRecord(id: 99, joint: "extra_servo")
            ]
        ).repaired()

        XCTAssertEqual(dupBook.motors.filter { $0.id == 23 }.count, 1)
        XCTAssertEqual(dupBook.motors.filter { $0.id == 99 }.count, 1)
        XCTAssertEqual(dupBook.motors.count, 16)

        let baseline = dupBook
        dupBook.life.walking_s += 30
        if let idx = dupBook.motors.firstIndex(where: { $0.id == 23 }) {
            dupBook.motors[idx].wear.torqued_s += 30
        }

        let delta = VetbookAnalytics.sessionDelta(current: dupBook, baseline: baseline)
        XCTAssertEqual(delta.life.walking_s, 30, accuracy: 0.01)
        XCTAssertEqual(delta.life.hottest_motor_c, 0)
        XCTAssertEqual(delta.life.lowest_volts, 0)
        XCTAssertTrue(delta.life.highs.isEmpty)
        XCTAssertEqual(delta.motor(forId: 23)?.wear.hottest_c ?? -1, 0)

        let sessionLamps = VetbookAnalytics.masterCautionLamps(for: delta, isSessionScope: true)
        let packLamp = sessionLamps.first(where: { $0.id == "pack" })
        XCTAssertEqual(packLamp?.severity, .nominal)
        XCTAssertEqual(packLamp?.valueText, "Lifetime")
    }

    // MARK: - Demo Session Integration

    @MainActor
    func testDemoSessionPopulatesVetbookAndPureTurnDoesNotAddDistance() async throws {
        let demo = DemoRobotSession(startWalking: true)
        demo.connect()

        let initialBook = try XCTUnwrap(demo.telemetry.vetbook)
        XCTAssertEqual(initialBook.motors.count, 15)
        XCTAssertGreaterThan(VetbookAnalytics.totalServosReplaced(in: initialBook), 0)

        let emptyOutcome = try await demo.addVetbookNote("   ")
        XCTAssertFalse(emptyOutcome.accepted)

        let validOutcome = try await demo.addVetbookNote("Fresh beak trim")
        XCTAssertTrue(validOutcome.accepted)
        XCTAssertEqual(demo.telemetry.vetbook?.events.last?.text, "Fresh beak trim")

        let beforeSounds = demo.telemetry.vetbook?.life.tallies[VetbookKey.sounds] ?? 0
        await demo.playQuack()
        let afterSounds = demo.telemetry.vetbook?.life.tallies[VetbookKey.sounds] ?? 0
        XCTAssertEqual(afterSounds, beforeSounds + 1, accuracy: 0.001)

        // Pure in-place yaw turn should increment turned_rad without adding walking distance_m
        let distBefore = demo.telemetry.vetbook?.life.distance_m ?? 0
        let turnBefore = demo.telemetry.vetbook?.life.turned_rad ?? 0
        demo.setMove(vx: 0, vy: 0, vyaw: 1.2)
        try await Task.sleep(nanoseconds: 1_250_000_000)
        demo.setMove(vx: 0, vy: 0, vyaw: 0)
        let distAfter = demo.telemetry.vetbook?.life.distance_m ?? 0
        let turnAfter = demo.telemetry.vetbook?.life.turned_rad ?? 0
        XCTAssertEqual(distAfter, distBefore, accuracy: 0.001)
        XCTAssertGreaterThan(turnAfter, turnBefore)

        await demo.disconnect()
    }

    // MARK: - Log Safety, Plurals & X-Ray Resolution

    func testHasNewMatchingNoteDetectsOnlyNewAppendsAndRingBufferShifts() {
        let existing = [
            VetbookEvent(at: 100, kind: "note", text: "Servo check"),
            VetbookEvent(at: 200, kind: "charge", text: "Charged")
        ]

        // Identical sequence does NOT falsely match the earlier "Servo check"
        XCTAssertFalse(Vetbook.hasNewMatchingNote(before: existing, after: existing, text: "Servo check"))

        // Appending a new identical "Servo check" returns true
        let appended = existing + [VetbookEvent(at: 300, kind: "note", text: "Servo check")]
        XCTAssertTrue(Vetbook.hasNewMatchingNote(before: existing, after: appended, text: "Servo check"))

        // Full 300-event ring buffer shift with a newly appended note at the end
        let fullBefore = (0..<Vetbook.maxEvents).map { idx in
            VetbookEvent(at: UInt64(idx), kind: "note", text: idx == 5 ? "Servo check" : "entry-\(idx)")
        }
        let fullUnchanged = fullBefore
        XCTAssertFalse(Vetbook.hasNewMatchingNote(before: fullBefore, after: fullUnchanged, text: "Servo check"))

        let fullShifted = Array(fullBefore.dropFirst()) + [VetbookEvent(at: 999, kind: "note", text: "Servo check")]
        XCTAssertTrue(Vetbook.hasNewMatchingNote(before: fullBefore, after: fullShifted, text: "Servo check"))
    }

    @MainActor
    func testPendingNoteUncertaintyLegacyDecodingAndUndoRestore() throws {
        // Legacy note JSON without `deliveryUncertain` decodes cleanly as false
        let legacyId = UUID()
        let legacyJson = """
        {"id":"\(legacyId.uuidString)","text":"Legacy queued note","createdAt":"2026-11-28T00:00:00Z"}
        """
        let jsonDec = JSONDecoder()
        jsonDec.dateDecodingStrategy = .iso8601
        let decodedLegacy = try jsonDec.decode(PendingVetbookNote.self, from: Data(legacyJson.utf8))
        XCTAssertFalse(decodedLegacy.deliveryUncertain)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quackdeck-vetbook-undo-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = VetbookCacheStore(baseDirectory: tempDir)
        try store.saveBook(Vetbook(opened: 1_730_000_000).repaired(), robotId: "duck-undo", duckName: "Phoebe")
        let n1 = PendingVetbookNote(text: "First note")
        let n2 = PendingVetbookNote(text: "Second note", deliveryUncertain: true)
        try store.enqueuePendingNote(robotId: "duck-undo", duckName: "Phoebe", note: n1)
        try store.enqueuePendingNote(robotId: "duck-undo", duckName: "Phoebe", note: n2)

        let vault = RobotVault(
            keychainService: "com.caricio.quackdeck.tests.\(UUID().uuidString)",
            defaultsKey: "com.caricio.quackdeck.tests.ducks.\(UUID().uuidString)"
        )
        let duck = PairedDuck(robotId: "duck-undo", name: "Phoebe")
        try vault.save(duck: duck, pskHex: String(repeating: "b", count: 64))

        let appState = AppState(vault: vault, vetbookCacheStore: store)
        appState.removePendingVetbookNote(robotId: "duck-undo", noteId: n1.id)
        XCTAssertEqual(store.load(robotId: "duck-undo")?.pendingNotes.map(\.id), [n2.id])
        XCTAssertEqual(appState.lastRemovedPendingNote?.note.id, n1.id)

        appState.undoRemovePendingVetbookNote()
        XCTAssertNil(appState.lastRemovedPendingNote)
        XCTAssertEqual(store.load(robotId: "duck-undo")?.pendingNotes.map(\.id), [n1.id, n2.id])
    }

    @MainActor
    func testPluralizationRatingLookupAndOpenJointInXRayResolution() {
        XCTAssertEqual(VetbookAnalytics.plural(0, singular: "trip"), "0 trips")
        XCTAssertEqual(VetbookAnalytics.plural(1, singular: "trip"), "1 trip")
        XCTAssertEqual(VetbookAnalytics.plural(2, singular: "swap"), "2 swaps")

        let book = Vetbook(opened: 1_730_000_000).repaired()
        let ratings = VetbookAnalytics.ratings(for: book)
        XCTAssertNotNil(ratings.value(forCode: "STA"))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quackdeck-xray-res-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = VetbookCacheStore(baseDirectory: tempDir)
        let vault = RobotVault(
            keychainService: "com.caricio.quackdeck.tests.\(UUID().uuidString)",
            defaultsKey: "com.caricio.quackdeck.tests.ducks.\(UUID().uuidString)"
        )
        let appState = AppState(vault: vault, vetbookCacheStore: store)
        XCTAssertFalse(appState.canOpenJointInXRay(jointName: "left_knee"))

        appState.startDemoMode(startWalking: true)
        XCTAssertTrue(appState.canOpenJointInXRay(jointName: "left_knee"))
        XCTAssertFalse(appState.canOpenJointInXRay(jointName: "nonexistent_joint"))

        appState.openJointInXRay(jointName: "right_ankle", isLandscape: false)
        XCTAssertEqual(appState.selectedXRayJointId, 14)
        XCTAssertEqual(appState.selectedVetbookSubtab, .xray)
    }

    func testReal3DMicroduckSceneBundlesAll15RealServoNodes() throws {
        let appBundle = Bundle(for: LiveRobotSession.self)
        let sceneURL = try XCTUnwrap(
            appBundle.url(forResource: "MicroduckReal", withExtension: "scn"),
            "MicroduckReal.scn must be bundled inside QuackDeck.app"
        )
        let scene = try SCNScene(url: sceneURL, options: nil)

        let expectedIds: [UInt8] = [10, 11, 12, 13, 14, 20, 21, 22, 23, 24, 30, 31, 32, 33, 34]
        for id in expectedIds {
            let node = try XCTUnwrap(
                scene.rootNode.childNode(withName: "servo_\(id)", recursively: true),
                "Missing servo_\(id) node in MicroduckReal.scn"
            )
            XCTAssertNotNil(node.geometry, "servo_\(id) must have STL geometry")
        }

        var foundDisallowedCable = false
        scene.rootNode.enumerateChildNodes { node, _ in
            if let name = node.name?.lowercased(),
               name.contains("ribbon") || name.contains("cable") {
                foundDisallowedCable = true
            }
        }
        XCTAssertFalse(foundDisallowedCable, "MicroduckReal.scn must not include any ribbon cable")
    }

    @MainActor
    func testMicroduck3DCameraPresetsOverrideDraggedFreeCamera() throws {
        let scnView = SCNView(frame: CGRect(x: 0, y: 0, width: 320, height: 320))
        let coordinator = Microduck3DSceneView.Coordinator(onSelectJoint: { _ in })
        coordinator.configure(scnView: scnView)
        coordinator.applyCameraPreset(.iso3D, animated: false)

        // Simulate user drag + SceneKit detaching pointOfView onto an internal free-view camera.
        scnView.defaultCameraController.rotateBy(x: 65, y: 25)
        let freeCam = SCNNode()
        freeCam.name = "kSCNFreeViewCameraName"
        let cam = SCNCamera()
        cam.fieldOfView = 50.0
        freeCam.camera = cam
        freeCam.position = SCNVector3(0.4, 0.5, -0.3)
        scnView.scene?.rootNode.addChildNode(freeCam)
        scnView.pointOfView = freeCam

        coordinator.applyCameraPreset(.front, animated: false)
        let frontPov = try XCTUnwrap(scnView.pointOfView)
        XCTAssertEqual(frontPov.position.x, 0.0, accuracy: 0.002)
        XCTAssertEqual(frontPov.position.y, 0.145, accuracy: 0.002)
        XCTAssertEqual(frontPov.position.z, 0.51, accuracy: 0.002)
        XCTAssertEqual(frontPov.camera?.fieldOfView ?? 0, 34.0, accuracy: 0.01)

        scnView.defaultCameraController.rotateBy(x: -40, y: 15)
        coordinator.applyCameraPreset(.side, animated: false)
        let sidePov = try XCTUnwrap(scnView.pointOfView)
        XCTAssertEqual(sidePov.position.x, -0.51, accuracy: 0.002)
        XCTAssertEqual(sidePov.position.y, 0.145, accuracy: 0.002)
        XCTAssertEqual(sidePov.position.z, 0.0, accuracy: 0.002)
        XCTAssertEqual(sidePov.camera?.fieldOfView ?? 0, 34.0, accuracy: 0.01)

        scnView.defaultCameraController.rotateBy(x: 30, y: -20)
        coordinator.applyCameraPreset(.iso3D, animated: false)
        let isoPov = try XCTUnwrap(scnView.pointOfView)
        let d: Float = 0.52
        let az: Float = 26.0 * .pi / 180.0
        let el: Float = 10.0 * .pi / 180.0
        XCTAssertEqual(isoPov.position.x, d * cos(el) * sin(az), accuracy: 0.002)
        XCTAssertEqual(isoPov.position.y, 0.142 + d * sin(el), accuracy: 0.002)
        XCTAssertEqual(isoPov.position.z, d * cos(el) * cos(az), accuracy: 0.002)
        XCTAssertEqual(isoPov.camera?.fieldOfView ?? 0, 34.0, accuracy: 0.01)
    }
}
