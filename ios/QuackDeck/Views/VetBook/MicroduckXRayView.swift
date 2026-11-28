import Charts
import SwiftUI
import UIKit

enum XRayProjectionMode: String, CaseIterable, Sendable, Equatable {
    case iso3D
    case front
    case side
    case quad

    var title: String {
        switch self {
        case .iso3D: return "3D"
        case .front: return "FRONT"
        case .side: return "SIDE"
        case .quad: return "QUAD"
        }
    }
}

struct MicroduckXRayView: View {
    let book: Vetbook
    @Binding var selectedJointId: UInt8
    @Binding var lens: VetbookXRayLens
    @Binding var symmetryMode: VetbookSymmetryMode
    var liveRobotState: RobotState?
    var isSessionScope: Bool = false
    var onSwitchToLifetime: (() -> Void)? = nil

    @State private var projection: XRayProjectionMode = .iso3D
    @State private var cameraResetTrigger: Int = 0
    @State private var showAllSymmetryPairs: Bool = false

    private struct QuadPoint: Identifiable {
        let id: UInt8
        let name: String
        let workAh: Double
        let hottestC: Double
        let hasTrip: Bool
        let hasRetired: Bool
        let color: Color
    }

    private var maxWorkAh: Double {
        max(0.05, book.motors.map { VetbookAnalytics.workAh($0.wear) }.max() ?? 1)
    }

    private var maxTurns: Double {
        max(10, book.motors.map { VetbookAnalytics.turns($0.wear) }.max() ?? 100)
    }

    private var selectedMotor: VetbookMotorRecord? {
        book.motors.first { $0.id == selectedJointId } ?? book.motors.first
    }

    private var motorColorMap: [UInt8: UIColor] {
        var map: [UInt8: UIColor] = [:]
        map.reserveCapacity(book.motors.count)
        for motor in book.motors {
            map[motor.id] = UIColor(color(for: motor))
        }
        return map
    }

    private var orderedMotorsForStrip: [VetbookMotorRecord] {
        let order: [UInt8] = [30, 31, 32, 33, 34, 20, 21, 22, 23, 24, 10, 11, 12, 13, 14]
        let byId = Dictionary(uniqueKeysWithValues: book.motors.map { ($0.id, $0) })
        let ordered = order.compactMap { byId[$0] }
        let remaining = book.motors.filter { !order.contains($0.id) }.sorted { $0.id < $1.id }
        return ordered + remaining
    }

    var body: some View {
        VStack(spacing: 8) {
            controlsHeader

            switch projection {
            case .iso3D, .front, .side:
                microduck3DStageCard
                servoQuickSelectorStrip
            case .quad:
                quadrantChartCard
            }

            lensStrip

            bilateralSymmetryCard
        }
    }

    private var controlsHeader: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(XRayProjectionMode.allCases, id: \.self) { mode in
                    Button {
                        QuackHaptics.light()
                        projection = mode
                        if mode != .quad {
                            cameraResetTrigger += 1
                        }
                    } label: {
                        Text(mode.title)
                            .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(projection == mode ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.78))
                            .padding(.horizontal, 8)
                            .frame(minHeight: 34)
                            .background(Capsule().fill(projection == mode ? QuackTheme.acidCyan : Color.clear))
                            .frame(minHeight: QuackTheme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.quackTouch)
                }
            }
            .padding(.horizontal, 4)
            .frame(minHeight: QuackTheme.minTouchTarget)
            .background(Capsule().fill(QuackTheme.inkCard))
            .overlay(Capsule().strokeBorder(QuackTheme.subtleBorder, lineWidth: 1))

            Spacer(minLength: 4)

            Button {
                QuackHaptics.light()
                symmetryMode = (symmetryMode == .swapSafeAvgMa) ? .rawWorkAh : .swapSafeAvgMa
            } label: {
                Text(symmetryMode.title)
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(QuackTheme.acidCyan)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 34)
                    .background(
                        Capsule()
                            .fill(QuackTheme.acidCyan.opacity(0.12))
                            .overlay(Capsule().strokeBorder(QuackTheme.acidCyan.opacity(0.35), lineWidth: 1))
                    )
                    .frame(minHeight: QuackTheme.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.quackTouch)
        }
    }

    // MARK: - 3D SceneKit CAD X-Ray Stage (Real STL Assembly)

    private var microduck3DStageCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(QuackTheme.inkCard)
                .overlay(
                    RadialGradient(
                        colors: [
                            QuackTheme.acidCyan.opacity(0.14),
                            Color.clear,
                        ],
                        center: .center,
                        startRadius: 24,
                        endRadius: 220
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(QuackTheme.cardBorder, lineWidth: 1)
                )

            Microduck3DSceneView(
                motorColors: motorColorMap,
                selectedJointId: selectedJointId,
                projection: projection,
                cameraResetTrigger: cameraResetTrigger
            ) { tappedId in
                QuackHaptics.light()
                selectedJointId = tappedId
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Spacer()

                    Button {
                        QuackHaptics.light()
                        cameraResetTrigger += 1
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.86))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(QuackTheme.inkSurface.opacity(0.84)))
                            .overlay(Circle().strokeBorder(QuackTheme.subtleBorder, lineWidth: 1))
                            .frame(width: QuackTheme.minTouchTarget, height: QuackTheme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.quackTouch)
                    .accessibilityLabel("Reset 3D camera")
                }

                if isSessionScope && lens == .heat {
                    sessionHeatBanner
                }

                Spacer()

                HStack(alignment: .bottom, spacing: 8) {
                    if let motor = selectedMotor {
                        selectedServoHudPill(motor: motor)
                    }

                    Spacer()

                    Text("DRAG 360° · TAP SERVO")
                        .font(QuackTheme.monoValue(size: 8.5, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.45))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(QuackTheme.inkSurface.opacity(0.70)))
                }
            }
            .padding(10)
        }
        .frame(height: 332)
    }

    private func selectedServoHudPill(motor: VetbookMotorRecord) -> some View {
        let tint = color(for: motor)
        return HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            Text("#\(motor.id) \(VetbookAnalytics.formatJointName(motor.joint))")
                .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                .foregroundStyle(QuackTheme.creamText)
                .lineLimit(1)
            Text(lensShortMetric(for: motor))
                .font(QuackTheme.monoValue(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(QuackTheme.inkSurface.opacity(0.88)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 1))
    }

    private func lensShortMetric(for motor: VetbookMotorRecord) -> String {
        switch lens {
        case .status:
            if motor.wear.trips.total > 0 { return "\(motor.wear.trips.total) TRIP" }
            if !isSessionScope && motor.wear.hottest_c > 0 { return String(format: "%.0f°C", motor.wear.hottest_c) }
            return "OK"
        case .heat:
            if isSessionScope || motor.wear.hottest_c <= 0 { return "LIFETIME" }
            return String(format: "%.0f°C", motor.wear.hottest_c)
        case .work:
            return String(format: "%.2f Ah", VetbookAnalytics.workAh(motor.wear))
        case .travel:
            return "\(Int(VetbookAnalytics.turns(motor.wear)))T"
        case .swaps:
            return motor.retired.isEmpty ? "ORIG" : "\(motor.retired.count) SWAP"
        }
    }

    private var servoQuickSelectorStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(orderedMotorsForStrip) { motor in
                        servoSelectorPill(motor: motor)
                            .id(motor.id)
                    }
                }
                .padding(.horizontal, 2)
            }
            .onChange(of: selectedJointId, initial: true) { _, newId in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    private func servoSelectorPill(motor: VetbookMotorRecord) -> some View {
        let isSelected = (motor.id == selectedJointId)
        let tint = color(for: motor)
        let hasTrip = motor.wear.trips.total > 0
        let hasRetired = !motor.retired.isEmpty

        return Button {
            QuackHaptics.light()
            selectedJointId = motor.id
        } label: {
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(tint)
                        .frame(width: 7, height: 7)
                    Text("#\(motor.id)")
                        .font(QuackTheme.monoValue(size: 11, weight: .bold))
                        .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText)
                    Text(shortJointLabel(motor.joint))
                        .font(QuackTheme.monoValue(size: 10, weight: .semibold))
                        .foregroundStyle(isSelected ? QuackTheme.inkSurface.opacity(0.88) : QuackTheme.creamText.opacity(0.66))
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(
                    Capsule()
                        .fill(isSelected ? QuackTheme.acidCyan : QuackTheme.inkCard)
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? QuackTheme.acidCyan : tint.opacity(0.45), lineWidth: 1)
                        )
                )
                .frame(minHeight: QuackTheme.minTouchTarget)
                .contentShape(Rectangle())

                if hasTrip || hasRetired {
                    Circle()
                        .fill(hasTrip ? QuackTheme.dangerRed : QuackTheme.acidMagenta)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(QuackTheme.inkBg, lineWidth: 1))
                        .offset(x: -1, y: 4)
                }
            }
        }
        .buttonStyle(.quackTouch)
        .accessibilityLabel("\(VetbookAnalytics.formatJointName(motor.joint)), joint \(motor.id)")
        .accessibilityValue(isSelected ? "Selected" : "")
    }

    private func shortJointLabel(_ joint: String) -> String {
        joint
            .replacingOccurrences(of: "left_", with: "L ")
            .replacingOccurrences(of: "right_", with: "R ")
            .replacingOccurrences(of: "hip_", with: "")
            .replacingOccurrences(of: "neck_", with: "N ")
            .replacingOccurrences(of: "head_", with: "H ")
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }

    private var sessionHeatBanner: some View {
        Button {
            QuackHaptics.light()
            onSwitchToLifetime?()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: QuackIcon.thermalWarm)
                    .font(.system(size: 10.5, weight: .bold))
                Text("Peak heat is lifetime-only · View Lifetime")
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
            }
            .foregroundStyle(QuackTheme.warnYellow)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(QuackTheme.inkSurface.opacity(0.92))
                    .overlay(Capsule().strokeBorder(QuackTheme.warnYellow.opacity(0.5), lineWidth: 1))
            )
            .frame(minHeight: QuackTheme.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.quackTouch)
    }

    // MARK: - Fatigue Quadrant (Swift Charts, measured temperatures only)

    private var quadrantChartCard: some View {
        let measuredPoints: [QuadPoint] = isSessionScope ? [] : book.motors.compactMap { motor in
            guard motor.wear.hottest_c > 0 else { return nil }
            return QuadPoint(
                id: motor.id,
                name: motor.joint,
                workAh: VetbookAnalytics.workAh(motor.wear),
                hottestC: motor.wear.hottest_c,
                hasTrip: motor.wear.trips.total > 0,
                hasRetired: !motor.retired.isEmpty,
                color: color(for: motor)
            )
        }
        let unmeasuredCount = book.motors.count - measuredPoints.count
        let maxX = max(1.0, (measuredPoints.map(\.workAh).max() ?? 1.0) * 1.15)
        let maxY = max(76.0, (measuredPoints.map(\.hottestC).max() ?? 68.0) + 6.0)
        let minY = max(20.0, min(35.0, (measuredPoints.map(\.hottestC).min() ?? 35.0) - 5.0))

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("THERMAL × WORK FATIGUE QUADRANT")
                    .font(QuackTheme.monoValue(size: 10, weight: .bold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                Spacer()
                if !isSessionScope {
                    Text(unmeasuredCount > 0 ? "\(unmeasuredCount) awaiting temp" : "Tap point")
                        .font(.caption2)
                        .foregroundStyle(unmeasuredCount > 0 ? QuackTheme.warnYellow : QuackTheme.creamText.opacity(0.55))
                }
            }

            if isSessionScope {
                VStack(spacing: 10) {
                    Text("Peak heat is lifetime-only")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(QuackTheme.creamText)
                    Text("Session deltas track work, hot seconds, and trips, but cumulative peak °C is only recorded across lifetime wear.")
                        .font(.caption)
                        .foregroundStyle(QuackTheme.creamText.opacity(0.62))
                        .multilineTextAlignment(.center)
                    if let onSwitchToLifetime {
                        Button {
                            QuackHaptics.light()
                            onSwitchToLifetime()
                        } label: {
                            Text("View Lifetime")
                                .font(QuackTheme.monoValue(size: 11.5, weight: .bold))
                                .foregroundStyle(QuackTheme.inkSurface)
                                .padding(.horizontal, 16)
                                .frame(minHeight: QuackTheme.minTouchTarget)
                                .background(Capsule().fill(QuackTheme.acidCyan))
                        }
                        .buttonStyle(.quackTouch)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 220)
            } else if measuredPoints.isEmpty {
                VStack(spacing: 6) {
                    Text("No recorded servo peak temperatures yet.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                    Text("Run a walking session on the robot to collect per-servo peak heat readings.")
                        .font(.caption2)
                        .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 220)
            } else {
                Chart {
                    RuleMark(y: .value("Hot", Vetbook.hotThresholdC))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(QuackTheme.warnYellow.opacity(0.75))
                        .annotation(position: .top, alignment: .leading) {
                            Text("60 °C HOT_C")
                                .font(QuackTheme.monoValue(size: 8.5, weight: .bold))
                                .foregroundStyle(QuackTheme.warnYellow)
                        }

                    RuleMark(y: .value("Peak", Vetbook.highHeatReferenceC))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(QuackTheme.dangerRed.opacity(0.75))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("70 °C PEAK")
                                .font(QuackTheme.monoValue(size: 8.5, weight: .bold))
                                .foregroundStyle(QuackTheme.dangerRed)
                        }

                    ForEach(measuredPoints) { pt in
                        let isSelected = pt.id == selectedJointId
                        PointMark(
                            x: .value("Work Ah", pt.workAh),
                            y: .value("Peak °C", pt.hottestC)
                        )
                        .symbolSize(isSelected ? 180 : 88)
                        .foregroundStyle(isSelected ? QuackTheme.acidCyan : pt.color)
                        .annotation(position: .top, spacing: 2) {
                            Text("\(pt.id)")
                                .font(QuackTheme.monoValue(size: 8.5, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? QuackTheme.acidCyan : QuackTheme.creamText.opacity(0.75))
                        }
                    }
                }
                .chartXScale(domain: 0...maxX)
                .chartYScale(domain: minY...maxY)
                .chartXAxisLabel("Work (Ah)", alignment: .center)
                .chartYAxisLabel("Peak °C")
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel().foregroundStyle(QuackTheme.creamText.opacity(0.55))
                    }
                }
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel().foregroundStyle(QuackTheme.creamText.opacity(0.55))
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let plotFrame = proxy.plotFrame else { return }
                                let origin = geo[plotFrame].origin
                                let rel = CGPoint(x: location.x - origin.x, y: location.y - origin.y)
                                var bestId: UInt8?
                                var bestDist: CGFloat = 44
                                for pt in measuredPoints {
                                    guard let px = proxy.position(forX: pt.workAh),
                                          let py = proxy.position(forY: pt.hottestC) else { continue }
                                    let d = hypot(px - rel.x, py - rel.y)
                                    if d < bestDist {
                                        bestDist = d
                                        bestId = pt.id
                                    }
                                }
                                if let bestId {
                                    QuackHaptics.light()
                                    selectedJointId = bestId
                                }
                            }
                    }
                }
                .frame(height: 256)
            }
        }
        .padding(14)
        .quackInsetCard(cornerRadius: 18)
    }

    // MARK: - Lenses

    private var lensStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VetbookXRayLens.allCases, id: \.self) { candidate in
                    let isSelected = lens == candidate
                    Button {
                        QuackHaptics.light()
                        lens = candidate
                    } label: {
                        Text(candidate.title)
                            .font(QuackTheme.monoValue(size: 11, weight: .bold))
                            .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.78))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(Capsule().fill(isSelected ? QuackTheme.duckOrange : QuackTheme.inkCard))
                            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : QuackTheme.subtleBorder, lineWidth: 1))
                            .frame(minHeight: QuackTheme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.quackTouch)
                }
            }
        }
    }

    // MARK: - Dedicated Bilateral Symmetry Card (Robot R vs Robot L Below Schematic)

    private var bilateralSymmetryCard: some View {
        let pairs = VetbookAnalytics.bilateralPairs(in: book, mode: symmetryMode)
        let focusedPair = pairs.first { $0.leftId == selectedJointId || $0.rightId == selectedJointId }
            ?? pairs.first(where: { $0.key == "knee" })
            ?? pairs.first
        let visiblePairs: [BilateralLegPair] = showAllSymmetryPairs ? pairs : (focusedPair.map { [$0] } ?? pairs)
        let maxPairVal = max(0.01, pairs.flatMap { [$0.leftValue, $0.rightValue] }.max() ?? 1)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(
                    showAllSymmetryPairs
                        ? "BILATERAL · ALL 5 PAIRS (\(symmetryMode.shortTitle))"
                        : "BILATERAL · \((focusedPair?.fullLabel ?? "KNEE").uppercased()) (\(symmetryMode.shortTitle))"
                )
                .font(QuackTheme.monoValue(size: 10, weight: .bold))
                .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                Button {
                    QuackHaptics.light()
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showAllSymmetryPairs.toggle()
                    }
                } label: {
                    Text(showAllSymmetryPairs ? "Focused ▴" : "All 5 pairs ▾")
                        .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                        .foregroundStyle(QuackTheme.acidCyan)
                        .padding(.horizontal, 8)
                        .frame(minHeight: QuackTheme.minTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.quackTouch)
            }

            HStack {
                Text("← ROBOT RIGHT")
                    .foregroundStyle(QuackTheme.duckOrange)
                Spacer()
                Text("0")
                    .foregroundStyle(QuackTheme.creamText.opacity(0.5))
                Spacer()
                Text("ROBOT LEFT →")
                    .foregroundStyle(QuackTheme.acidCyan)
            }
            .font(QuackTheme.monoValue(size: 9.5, weight: .bold))

            ForEach(visiblePairs) { pair in
                bilateralPairRow(pair: pair, maxVal: maxPairVal)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .quackInsetCard(cornerRadius: 16)
    }

    private func bilateralPairRow(pair: BilateralLegPair, maxVal: Double) -> some View {
        let isFocused = selectedJointId == pair.leftId || selectedJointId == pair.rightId
        let skewColor: Color = pair.skewPercent >= 28 ? QuackTheme.dangerRed : (pair.skewPercent >= 15 ? QuackTheme.warnYellow : QuackTheme.acidCyan)
        let formatStr = symmetryMode == .swapSafeAvgMa ? "%.0f" : "%.1f"

        return HStack(spacing: 8) {
            Text("R #\(pair.rightId) \(String(format: formatStr, pair.rightValue))")
                .font(QuackTheme.monoValue(size: 11, weight: .bold))
                .foregroundStyle(QuackTheme.duckOrange)
                .frame(width: 74, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            VStack(spacing: 3) {
                HStack(spacing: 4) {
                    Text(pair.fullLabel)
                        .font(QuackTheme.monoValue(size: 9.5, weight: .semibold))
                        .foregroundStyle(isFocused ? QuackTheme.creamText : QuackTheme.creamText.opacity(0.7))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(String(format: "%.0f%%", pair.skewPercent))
                        .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                        .foregroundStyle(skewColor)
                }

                GeometryReader { geo in
                    let zeroLineWidth: CGFloat = 2
                    let trackGap: CGFloat = 3
                    let halfW = max(1, (geo.size.width - zeroLineWidth - trackGap * 2) * 0.5)
                    let rightFrac = pair.rightValue > 0 ? min(1, max(0, pair.rightValue / maxVal)) : 0
                    let leftFrac = pair.leftValue > 0 ? min(1, max(0, pair.leftValue / maxVal)) : 0
                    let rightBar = rightFrac > 0 ? max(2, halfW * CGFloat(rightFrac)) : 0
                    let leftBar = leftFrac > 0 ? max(2, halfW * CGFloat(leftFrac)) : 0

                    HStack(spacing: trackGap) {
                        ZStack(alignment: .trailing) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.white.opacity(0.07))
                            if rightBar > 0 {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(QuackTheme.duckOrange)
                                    .frame(width: rightBar)
                            }
                        }
                        .frame(width: halfW, height: 6)

                        Rectangle()
                            .fill(QuackTheme.creamText.opacity(0.45))
                            .frame(width: zeroLineWidth, height: 10)

                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.white.opacity(0.07))
                            if leftBar > 0 {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(QuackTheme.acidCyan)
                                    .frame(width: leftBar)
                            }
                        }
                        .frame(width: halfW, height: 6)
                    }
                }
                .frame(height: 10)
            }

            Text("\(String(format: formatStr, pair.leftValue)) #\(pair.leftId) L")
                .font(QuackTheme.monoValue(size: 11, weight: .bold))
                .foregroundStyle(QuackTheme.acidCyan)
                .frame(width: 74, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isFocused ? Color.white.opacity(0.06) : Color.clear)
        )
    }

    // MARK: - Joint Color Coding

    private func color(for motor: VetbookMotorRecord) -> Color {
        switch lens {
        case .status:
            if motor.wear.trips.total > 0 { return QuackTheme.dangerRed }
            if motor.wear.hot_s > 0 || (!isSessionScope && motor.wear.hottest_c >= Vetbook.highHeatReferenceC) {
                return QuackTheme.duckOrange
            }
            if !isSessionScope && motor.wear.hottest_c >= Vetbook.hotThresholdC {
                return QuackTheme.warnYellow
            }
            return QuackTheme.okGreen
        case .heat:
            if isSessionScope || motor.wear.hottest_c <= 0 {
                return Color(hex: 0x6b7280)
            }
            if motor.wear.hottest_c >= Vetbook.highHeatReferenceC { return QuackTheme.dangerRed }
            if motor.wear.hottest_c >= Vetbook.hotThresholdC { return QuackTheme.duckOrange }
            if motor.wear.hottest_c >= Vetbook.warmThresholdC { return QuackTheme.warnYellow }
            return QuackTheme.acidCyan
        case .work:
            let ratio = VetbookAnalytics.workAh(motor.wear) / maxWorkAh
            if ratio >= 0.78 { return QuackTheme.acidMagenta }
            if ratio >= 0.50 { return QuackTheme.duckOrange }
            return QuackTheme.acidCyan
        case .travel:
            let ratio = VetbookAnalytics.turns(motor.wear) / maxTurns
            if ratio >= 0.78 { return QuackTheme.duckOrange }
            if ratio >= 0.45 { return QuackTheme.warnYellow }
            return QuackTheme.acidCyan
        case .swaps:
            if !motor.retired.isEmpty { return QuackTheme.acidMagenta }
            if motor.wear.trips.total > 0 { return QuackTheme.warnYellow }
            return Color.white.opacity(0.45)
        }
    }

}
