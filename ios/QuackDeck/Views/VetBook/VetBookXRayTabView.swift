import SwiftUI

enum XRayScopeMode: String, CaseIterable, Sendable, Equatable {
    case lifetime
    case session

    var title: String {
        switch self {
        case .lifetime: return "LIFETIME"
        case .session: return "SESSION"
        }
    }
}

struct VetBookXRayTabView: View {
    let appState: AppState
    let context: ActiveVetbookContext
    let book: Vetbook

    @State private var scope: XRayScopeMode = .lifetime
    @State private var lens: VetbookXRayLens = .status
    @State private var symmetryMode: VetbookSymmetryMode = .swapSafeAvgMa
    @State private var isCautionExpanded: Bool = false

    private var hasSessionBaseline: Bool {
        context.sessionBaseline != nil
    }

    private var activeScope: XRayScopeMode {
        hasSessionBaseline ? scope : .lifetime
    }

    private var displayedBook: Vetbook {
        if activeScope == .session, let baseline = context.sessionBaseline {
            return VetbookAnalytics.sessionDelta(current: book, baseline: baseline)
        }
        return book
    }

    private var orderedJointIds: [UInt8] {
        displayedBook.motors.map(\.id)
    }

    private var selectedMotor: VetbookMotorRecord {
        if let found = displayedBook.motor(forId: appState.selectedXRayJointId) {
            return found
        }
        return displayedBook.motors.first ?? VetbookMotorRecord(id: 23, joint: "left_knee")
    }

    private var lifetimeMotorForSelection: VetbookMotorRecord {
        book.motor(forId: selectedMotor.id) ?? selectedMotor
    }

    var body: some View {
        @Bindable var bindableState = appState
        let lamps = VetbookAnalytics.masterCautionLamps(
            for: displayedBook,
            mode: symmetryMode,
            isSessionScope: activeScope == .session
        )

        VStack(spacing: 12) {
            scopeBar

            masterCautionSection(lamps: lamps)

            MicroduckXRayView(
                book: displayedBook,
                selectedJointId: $bindableState.selectedXRayJointId,
                lens: $lens,
                symmetryMode: $symmetryMode,
                liveRobotState: (context.isLive && !appState.telemetry.isRobotStateStale) ? appState.telemetry.robotState : nil,
                isSessionScope: activeScope == .session,
                onSwitchToLifetime: { scope = .lifetime }
            )

            dockedJointInspector
        }
        .onChange(of: hasSessionBaseline) { _, available in
            if !available && scope == .session {
                scope = .lifetime
            }
        }
    }

    // MARK: - Lifetime | Session Bar

    private var scopeBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(XRayScopeMode.allCases, id: \.self) { candidate in
                    let isEnabled = (candidate == .lifetime || hasSessionBaseline)
                    let isSelected = activeScope == candidate
                    Button {
                        QuackHaptics.light()
                        scope = candidate
                    } label: {
                        Text(candidate.title)
                            .font(QuackTheme.monoValue(size: 11, weight: .bold))
                            .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(isEnabled ? 0.75 : 0.35))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(isSelected ? QuackTheme.creamText : Color.clear))
                            .frame(minHeight: 38)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.quackTouch)
                    .disabled(!isEnabled)
                }
            }
            .padding(.horizontal, 3)
            .frame(minHeight: 44)
            .background(Capsule().fill(QuackTheme.inkCard))
            .overlay(Capsule().strokeBorder(QuackTheme.subtleBorder, lineWidth: 1))

            Spacer()

            if activeScope == .session {
                let elapsed = context.sessionStartedAt.map { Date().timeIntervalSince($0) } ?? 0
                Text("Sortie \(VetbookAnalytics.formatDuration(elapsed))")
                    .font(QuackTheme.monoValue(size: 11, weight: .medium))
                    .foregroundStyle(QuackTheme.acidCyan)

                Button {
                    QuackHaptics.medium()
                    if let rid = context.robotId {
                        appState.resetVetbookSessionBaseline(for: rid)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: QuackIcon.reset)
                            .font(.system(size: 12, weight: .semibold))
                        Text("Reset")
                            .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(QuackTheme.duckOrange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(QuackTheme.duckOrange.opacity(0.14)))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.quackTouch)
            } else {
                Text("\(displayedBook.motors.count) SERVOS · \(VetbookAnalytics.plural(VetbookAnalytics.totalServosReplaced(in: book), singular: "swap").uppercased())")
                    .font(QuackTheme.monoValue(size: 10.5, weight: .semibold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.62))
            }
        }
    }

    // MARK: - Compact Caution Summary + Full-Contrast 6-Lamp Disclosure

    @ViewBuilder
    private func masterCautionSection(lamps: [MasterCautionLamp]) -> some View {
        let worstSeverity = lamps.map(\.severity).max() ?? .nominal
        let summaryTint: Color = {
            switch worstSeverity {
            case .fault: return QuackTheme.dangerRed
            case .caution: return QuackTheme.warnYellow
            case .nominal: return QuackTheme.okGreen
            }
        }()
        let flagged = lamps.filter { $0.severity != .nominal }
        let summaryLine: String = {
            if flagged.isEmpty {
                return "ALL 6 SYSTEMS NOMINAL"
            }
            return flagged.prefix(3).map { "\($0.title) \($0.valueText)" }.joined(separator: " · ")
        }()

        VStack(spacing: 8) {
            Button {
                QuackHaptics.light()
                withAnimation(.easeInOut(duration: 0.18)) {
                    isCautionExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(summaryTint)
                        .frame(width: 7, height: 7)

                    Text(summaryLine.uppercased())
                        .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                        .foregroundStyle(worstSeverity == .nominal ? QuackTheme.creamText : summaryTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Spacer(minLength: 4)

                    Text(isCautionExpanded ? "HIDE ▴" : "6 LAMPS ▾")
                        .font(QuackTheme.monoValue(size: 10, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                }
                .padding(.horizontal, 12)
                .frame(minHeight: QuackTheme.minTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(worstSeverity == .nominal ? QuackTheme.inkCard : summaryTint.opacity(0.11))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(worstSeverity == .nominal ? QuackTheme.cardBorder : summaryTint.opacity(0.45), lineWidth: 1)
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.quackTouch)

            if isCautionExpanded {
                masterCautionGrid(lamps: lamps)
            }
        }
    }

    private func masterCautionGrid(lamps: [MasterCautionLamp]) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
            spacing: 6
        ) {
            ForEach(lamps) { lamp in
                let tint: Color = {
                    switch lamp.severity {
                    case .fault: return QuackTheme.dangerRed
                    case .caution: return QuackTheme.warnYellow
                    case .nominal: return QuackTheme.okGreen
                    }
                }()
                if let target = lamp.targetJointId {
                    Button {
                        QuackHaptics.light()
                        appState.selectedXRayJointId = target
                    } label: {
                        cautionLampBody(lamp: lamp, tint: tint, showsDrilldown: true)
                    }
                    .buttonStyle(.quackTouch)
                    .accessibilityHint("Selects joint \(target) in X-Ray")
                } else {
                    cautionLampBody(lamp: lamp, tint: tint, showsDrilldown: false)
                        .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func cautionLampBody(lamp: MasterCautionLamp, tint: Color, showsDrilldown: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Text(lamp.title)
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                Spacer(minLength: 0)
                if showsDrilldown {
                    Image(systemName: QuackIcon.chevronRight)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.48))
                }
            }
            Text(lamp.valueText)
                .font(QuackTheme.monoValue(size: 12.5, weight: .bold))
                .foregroundStyle(lamp.severity == .nominal ? QuackTheme.creamText : tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(lamp.detailText)
                .font(.caption2.weight(.medium))
                .foregroundStyle(QuackTheme.creamText.opacity(0.62))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: QuackTheme.minTouchTarget, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(lamp.severity == .nominal ? QuackTheme.inkCard : tint.opacity(0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(lamp.severity == .nominal ? QuackTheme.cardBorder : tint.opacity(0.45), lineWidth: 1)
                )
        )
    }

    // MARK: - Docked Joint Inspector

    private var dockedJointInspector: some View {
        let m = selectedMotor
        let avgMa = VetbookAnalytics.avgCurrentMa(m.wear)
        let workAh = VetbookAnalytics.workAh(m.wear)
        let turns = VetbookAnalytics.turns(m.wear)
        let pairMatch = VetbookAnalytics.bilateralPairs(in: displayedBook, mode: symmetryMode)
            .first { $0.leftId == m.id || $0.rightId == m.id }

        let liveInfo = liveTelemetryForJoint(jointName: m.joint)

        return VStack(alignment: .leading, spacing: 11) {
            // Header + ◀ / ▶ stepper + Note #ID shortcut
            HStack(spacing: 8) {
                Button {
                    stepJoint(delta: -1)
                } label: {
                    Image(systemName: QuackIcon.chevronLeft)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.quackTouch)
                .accessibilityLabel("Previous Joint")

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(VetbookAnalytics.formatJointName(m.joint).uppercased())
                            .font(QuackTheme.condensedDisplay(size: 18))
                            .foregroundStyle(QuackTheme.creamText)
                            .lineLimit(1)

                        Text("#\(m.id)")
                            .font(QuackTheme.monoValue(size: 11, weight: .bold))
                            .foregroundStyle(QuackTheme.inkBg)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(QuackTheme.acidCyan))
                    }

                    HStack(spacing: 6) {
                        if let ident = m.identity {
                            Text("Model \(ident.model) · FW v\(ident.firmware)")
                        } else {
                            Text("Torque \(VetbookAnalytics.formatDuration(m.wear.torqued_s))")
                        }
                        if m.installed >= Vetbook.validNtpTimestampFloor {
                            Text("· In \(VetbookAnalytics.formatDate(m.installed))")
                        }
                    }
                    .font(QuackTheme.monoValue(size: 10, weight: .medium))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    QuackHaptics.light()
                    appState.setVetbookNoteDraft("[#\(m.id) \(m.joint)] ", for: context.robotId)
                    appState.selectedVetbookSubtab = .log
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: QuackIcon.note)
                            .font(.system(size: 11, weight: .bold))
                        Text("Note")
                            .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(QuackTheme.duckOrange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(QuackTheme.duckOrange.opacity(0.15)))
                }
                .buttonStyle(.quackTouch)

                Button {
                    stepJoint(delta: 1)
                } label: {
                    Image(systemName: QuackIcon.chevronRight)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.quackTouch)
                .accessibilityLabel("Next Joint")
            }

            // Live overlay when connected & streaming fresh RobotState
            if let liveInfo {
                HStack(spacing: 10) {
                    Circle().fill(QuackTheme.okGreen).frame(width: 6, height: 6)
                    Text("LIVE JOINT")
                        .font(QuackTheme.monoValue(size: 10, weight: .bold))
                        .foregroundStyle(QuackTheme.okGreen)
                    Spacer()
                    if let currentMa = liveInfo.currentMa {
                        Text(String(format: "%.0f mA", currentMa))
                            .font(QuackTheme.monoValue(size: 11, weight: .bold))
                            .foregroundStyle(QuackTheme.acidCyan)
                    }
                    if let errDeg = liveInfo.errorDeg {
                        Text(String(format: "Δ%.1f° err", errDeg))
                            .font(QuackTheme.monoValue(size: 11, weight: .medium))
                            .foregroundStyle(errDeg >= 6 ? QuackTheme.warnYellow : QuackTheme.creamText.opacity(0.8))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9).fill(QuackTheme.okGreen.opacity(0.09)))
            } else if context.isLive && appState.telemetry.isRobotStateStale {
                HStack(spacing: 8) {
                    Circle().fill(QuackTheme.warnYellow).frame(width: 6, height: 6)
                    Text("LIVE JOINT STALE · WAITING FOR ROBOT.STATE")
                        .font(QuackTheme.monoValue(size: 10, weight: .bold))
                        .foregroundStyle(QuackTheme.warnYellow)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9).fill(QuackTheme.warnYellow.opacity(0.09)))
            }

            // 2x2 adaptive KPI tiles with readable scaling typography
            let isSessionHeat = activeScope == .session
            let heatValue = isSessionHeat
                ? "Lifetime only"
                : (m.wear.hottest_c > 0 ? String(format: "%.0f °C", m.wear.hottest_c) : "—")
            let heatSub = isSessionHeat
                ? "Switch to LIFE for °C"
                : String(format: "%.0fs hot (≥60°)", m.wear.hot_s)
            let heatAccent: Color = isSessionHeat
                ? QuackTheme.creamText.opacity(0.65)
                : (m.wear.hot_s > 0 ? QuackTheme.dangerRed : (m.wear.hottest_c >= Vetbook.hotThresholdC ? QuackTheme.warnYellow : QuackTheme.okGreen))

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                kpiTile(title: "AVG LOAD", value: String(format: "%.0f mA", avgMa), sub: "Swap-safe", accent: QuackTheme.acidCyan)
                kpiTile(title: "PEAK HEAT", value: heatValue, sub: heatSub, accent: heatAccent)
                kpiTile(title: "WORK", value: String(format: "%.2f Ah", workAh), sub: VetbookAnalytics.formatDuration(m.wear.torqued_s), accent: QuackTheme.creamText)
                kpiTile(title: "TURNS", value: "\(Int(turns.rounded()).formatted())", sub: "Shaft revolutions", accent: QuackTheme.creamText)
            }

            // Bilateral symmetry comparison for leg joints
            if let pairMatch {
                HStack(spacing: 8) {
                    Text("BILATERAL PAIR · \(pairMatch.fullLabel.uppercased())")
                        .font(QuackTheme.monoValue(size: 10, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.65))
                    Spacer()
                    Text(String(format: "L %.1f · R %.1f %@ (%.0f%% skew)",
                                pairMatch.leftValue, pairMatch.rightValue, pairMatch.unit, pairMatch.skewPercent))
                        .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                        .foregroundStyle(pairMatch.skewPercent >= 28 ? QuackTheme.dangerRed : (pairMatch.skewPercent >= 15 ? QuackTheme.warnYellow : QuackTheme.acidCyan))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
            }

            // Zero-safe 4-bit Trip LEDs
            VStack(alignment: .leading, spacing: 5) {
                Text("HARDWARE ERROR TRIPS")
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.55))

                HStack(spacing: 6) {
                    tripLed(label: "OVRLD", count: m.wear.trips.overload)
                    tripLed(label: "OVHT", count: m.wear.trips.overheat)
                    tripLed(label: "SHOCK", count: m.wear.trips.shock)
                    tripLed(label: "ENC", count: m.wear.trips.encoder)
                }
            }

            // Retired servo genealogy
            let retiredList = lifetimeMotorForSelection.retired
            if !retiredList.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("RETIRED SERVOS (\(retiredList.count))")
                        .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                        .foregroundStyle(QuackTheme.acidMagenta)

                    ForEach(retiredList.reversed()) { prev in
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.swap")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(QuackTheme.acidMagenta)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("Lasted \(VetbookAnalytics.formatDuration(prev.wear.torqued_s)) · Peak \(prev.wear.hottest_c > 0 ? String(format: "%.0f °C", prev.wear.hottest_c) : "—")")
                                    .font(QuackTheme.monoValue(size: 10.5, weight: .semibold))
                                    .foregroundStyle(QuackTheme.creamText)
                                Text("Installed \(VetbookAnalytics.formatDate(prev.installed)) → Removed \(VetbookAnalytics.formatDate(prev.removed)) · \(VetbookAnalytics.plural(prev.wear.trips.total, singular: "trip"))")
                                    .font(.caption2)
                                    .foregroundStyle(QuackTheme.creamText.opacity(0.62))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(QuackTheme.acidMagenta.opacity(0.1))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(QuackTheme.acidMagenta.opacity(0.32), lineWidth: 1))
                        )
                    }
                }
            }
        }
        .padding(14)
        .quackInsetCard(cornerRadius: 18)
    }

    private func kpiTile(title: String, value: String, sub: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.monospaced().weight(.bold))
                .foregroundStyle(QuackTheme.creamText.opacity(0.6))
                .lineLimit(1)
            Text(value)
                .font(.callout.monospacedDigit().weight(.bold))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Text(sub)
                .font(.caption2)
                .foregroundStyle(QuackTheme.creamText.opacity(0.58))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
    }

    private func tripLed(label: String, count: UInt64) -> some View {
        let lit = count > 0
        return HStack(spacing: 5) {
            Circle()
                .fill(lit ? QuackTheme.dangerRed : QuackTheme.creamText.opacity(0.2))
                .frame(width: 6, height: 6)
            Text(label)
                .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
            Spacer(minLength: 2)
            Text("\(count)")
                .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
        }
        .foregroundStyle(lit ? QuackTheme.dangerRed : QuackTheme.creamText.opacity(0.55))
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(lit ? QuackTheme.dangerRed.opacity(0.14) : Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(lit ? QuackTheme.dangerRed.opacity(0.45) : Color.clear, lineWidth: 1)
                )
        )
    }

    private func stepJoint(delta: Int) {
        let ids = orderedJointIds
        guard !ids.isEmpty else { return }
        QuackHaptics.light()
        let currentIndex = ids.firstIndex(of: selectedMotor.id) ?? 0
        let nextIndex = (currentIndex + delta + ids.count) % ids.count
        appState.selectedXRayJointId = ids[nextIndex]
    }

    private func liveTelemetryForJoint(jointName: String) -> (currentMa: Double?, errorDeg: Double?)? {
        guard (context.isLive || context.isDemo),
              !appState.telemetry.isRobotStateStale,
              let state = appState.telemetry.robotState else { return nil }
        let names = (appState.telemetry.model?.joint_names.count ?? 0) >= 15
            ? appState.telemetry.model!.joint_names
            : MicroduckJoints.defaultNames
        guard let idx = names.firstIndex(of: jointName) else { return nil }
        let currentMa = idx < state.currents_ma.count ? state.currents_ma[idx] : nil
        let errorDeg: Double? = (idx < state.joints.count && idx < state.targets.count)
            ? abs(state.targets[idx] - state.joints[idx]) * 180.0 / .pi
            : nil
        if currentMa == nil && errorDeg == nil { return nil }
        return (currentMa, errorDeg)
    }
}
