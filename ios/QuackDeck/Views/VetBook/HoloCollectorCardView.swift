import CoreMotion
import Observation
import SwiftUI

@MainActor
@Observable
final class MotionTiltController {
    private(set) var roll: Double = 0
    private(set) var pitch: Double = 0

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var isRunning: Bool = false

    func start() {
        guard !isRunning, manager.isDeviceMotionAvailable else { return }
        isRunning = true
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let targetRoll = max(-1.0, min(1.0, motion.attitude.roll / 0.45))
            let targetPitch = max(-1.0, min(1.0, (motion.attitude.pitch - 0.65) / 0.45))
            self.roll = self.roll * 0.8 + targetRoll * 0.2
            self.pitch = self.pitch * 0.8 + targetPitch * 0.2
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        manager.stopDeviceMotionUpdates()
        roll = 0
        pitch = 0
    }
}

struct HoloCollectorCardView: View {
    let duckName: String
    let robotId: String
    let book: Vetbook
    let isCompact: Bool

    @State private var isFlipped: Bool = false
    @State private var factIndex: Int = 0
    @State private var dragTiltX: Double = 0
    @State private var dragTiltY: Double = 0
    @State private var motionTilt = MotionTiltController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ratings: VetbookRatings { VetbookAnalytics.ratings(for: book) }
    private var mood: VetbookMood { VetbookAnalytics.mood(for: book) }
    private var unlockedBadges: [VetbookBadge] { VetbookAnalytics.badges(for: book).filter(\.isUnlocked) }
    private var facts: [String] { VetbookAnalytics.deriveFacts(book) }

    private var effectiveTiltX: Double {
        reduceMotion ? 0 : max(-1, min(1, motionTilt.roll * 0.65 + dragTiltX))
    }

    private var effectiveTiltY: Double {
        reduceMotion ? 0 : max(-1, min(1, motionTilt.pitch * 0.65 + dragTiltY))
    }

    var body: some View {
        let cardHeight: CGFloat = isCompact ? 186 : 196

        let statsSpeech = ratings.attributes.map { "\($0.code) \($0.value)" }.joined(separator: ", ")
        let factSpeech = facts.isEmpty ? "No fun facts yet." : facts[factIndex % facts.count]

        ZStack {
            frontFace
                .opacity(isFlipped ? 0 : 1)
                .allowsHitTesting(!isFlipped)
                .accessibilityHidden(isFlipped)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(duckName), overall rating \(ratings.overall), \(ratings.tier.displayLabel) tier, mood \(mood.title), \(mood.subtitle)")
                .accessibilityHint("Double-tap to flip to 6-axis stat radar")

            backFace
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(isFlipped ? 1 : 0)
                .allowsHitTesting(isFlipped)
                .accessibilityHidden(!isFlipped)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(duckName) 6-axis profile, overall \(ratings.overall). \(statsSpeech). Fun fact: \(factSpeech)")
                .accessibilityHint("Double-tap to flip back to summary card")
        }
        .frame(height: cardHeight)
        .rotation3DEffect(
            .degrees(isFlipped ? 180 : 0),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.65
        )
        .rotation3DEffect(
            .degrees(effectiveTiltX * 7.5),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.75
        )
        .rotation3DEffect(
            .degrees(-effectiveTiltY * 5.5),
            axis: (x: 1, y: 0, z: 0),
            perspective: 0.75
        )
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture {
            QuackHaptics.light()
            withAnimation(reduceMotion ? .none : .spring(response: 0.48, dampingFraction: 0.78)) {
                isFlipped.toggle()
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    guard !reduceMotion else { return }
                    dragTiltX = max(-1, min(1, Double(value.translation.width) / 140.0))
                    dragTiltY = max(-1, min(1, Double(value.translation.height) / 140.0))
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                        dragTiltX = 0
                        dragTiltY = 0
                    }
                }
        )
        .onAppear {
            if !reduceMotion {
                motionTilt.start()
            }
        }
        .onDisappear {
            motionTilt.stop()
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced {
                motionTilt.stop()
                dragTiltX = 0
                dragTiltY = 0
            } else {
                motionTilt.start()
            }
        }
        .accessibilityAction(named: "Flip Card") {
            QuackHaptics.light()
            withAnimation(reduceMotion ? .none : .spring(response: 0.48, dampingFraction: 0.78)) {
                isFlipped.toggle()
            }
        }
        .accessibilityAction(named: "Next Fun Fact") {
            guard !facts.isEmpty else { return }
            QuackHaptics.light()
            factIndex = (factIndex + 1) % facts.count
        }
    }

    private var frontFace: some View {
        let tier = ratings.tier
        let awakeHours = book.life.powered_s / 3600.0
        let ageText = awakeHours < 1
            ? String(format: "%.0fm awake", book.life.powered_s / 60.0)
            : String(format: "%.1fh awake", awakeHours)

        return ZStack {
            cardBackground(tier: tier)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    // OVR shield + pixel duck sprite
                    VStack(spacing: 4) {
                        HStack(spacing: 5) {
                            Text("\(ratings.overall)")
                                .font(QuackTheme.monoValue(size: 19, weight: .bold))
                                .foregroundStyle(tier.accentColor)
                            Text(ratings.position)
                                .font(QuackTheme.condensedDisplay(size: 11))
                                .foregroundStyle(QuackTheme.creamText.opacity(0.8))
                        }

                        PixelDuckHeadView(
                            moodKey: mood.key,
                            paletteMode: .fullColor,
                            isAnimated: true,
                            size: CGSize(width: isCompact ? 82 : 94, height: isCompact ? 59 : 67)
                        )
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.black.opacity(0.32))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(tier.accentColor.opacity(0.38), lineWidth: 1)
                                )
                        )
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(duckName.uppercased())
                                    .font(QuackTheme.condensedDisplay(size: isCompact ? 19 : 22))
                                    .foregroundStyle(QuackTheme.creamText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)

                                Text("\(tier.displayLabel) · \(ageText)")
                                    .font(QuackTheme.monoValue(size: 11, weight: .medium))
                                    .foregroundStyle(QuackTheme.creamText.opacity(0.72))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }

                            Spacer(minLength: 4)

                            moodStampPill
                        }

                        Text("\(ratings.personality.capitalized)\(ratings.starSign.map { " · \($0)" } ?? "")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(mood.color)
                            .lineLimit(1)

                        Text(mood.subtitle)
                            .font(.caption2)
                            .foregroundStyle(QuackTheme.creamText.opacity(0.78))
                            .lineLimit(1)

                        // Quick vitals row + top 3 badges
                        HStack(spacing: 6) {
                            statMiniChip(label: VetbookAnalytics.formatDistance(book.life.distance_m), tint: QuackTheme.acidCyan)
                            statMiniChip(label: VetbookAnalytics.plural(book.life.boots, singular: "boot"), tint: QuackTheme.creamText.opacity(0.8))

                            Spacer(minLength: 2)

                            HStack(spacing: 4) {
                                ForEach(unlockedBadges.prefix(3)) { badge in
                                    Text(badge.glyph)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(badge.color)
                                        .frame(width: 22, height: 22)
                                        .background(
                                            Circle()
                                                .fill(badge.color.opacity(0.16))
                                                .overlay(Circle().strokeBorder(badge.color.opacity(0.5), lineWidth: 1))
                                        )
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    Text("\(robotId)\(book.last_version.isEmpty ? "" : " · \(book.last_version)")")
                        .font(QuackTheme.monoValue(size: 10.5, weight: .medium))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.68))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    HStack(spacing: 4) {
                        Image(systemName: QuackIcon.flip)
                            .font(.system(size: 10, weight: .semibold))
                        Text("FLIP")
                            .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(tier.accentColor.opacity(0.92))
                }
            }
            .padding(14)
        }
    }

    private var backFace: some View {
        let tier = ratings.tier
        let activeFact: String = {
            guard !facts.isEmpty else { return "Connect and walk to unlock telemetry fun facts." }
            return facts[factIndex % facts.count]
        }()

        return ZStack {
            cardBackground(tier: tier)

            HStack(spacing: 12) {
                radarCanvas(attributes: ratings.attributes)
                    .frame(width: isCompact ? 136 : 150, height: isCompact ? 136 : 150)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("6-AXIS PROFILE")
                            .font(QuackTheme.condensedDisplay(size: 13))
                            .foregroundStyle(QuackTheme.acidCyan)

                        Spacer()

                        Text("OVR \(ratings.overall)")
                            .font(QuackTheme.monoValue(size: 11, weight: .bold))
                            .foregroundStyle(tier.accentColor)
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                        ForEach(ratings.attributes) { attr in
                            HStack(spacing: 4) {
                                Text(attr.code)
                                    .font(QuackTheme.monoValue(size: 10, weight: .medium))
                                    .foregroundStyle(QuackTheme.creamText.opacity(0.6))
                                Spacer()
                                Text("\(attr.value)")
                                    .font(QuackTheme.monoValue(size: 11, weight: .bold))
                                    .foregroundStyle(QuackTheme.creamText)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                        }
                    }

                    Spacer(minLength: 0)

                    if !facts.isEmpty {
                        Button {
                            QuackHaptics.light()
                            factIndex = (factIndex + 1) % max(1, facts.count)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("FUN FACT \((factIndex % facts.count) + 1)/\(facts.count)")
                                        .font(QuackTheme.monoValue(size: 9, weight: .bold))
                                        .foregroundStyle(QuackTheme.duckOrange)
                                    Spacer()
                                    Text("NEXT ▸")
                                        .font(QuackTheme.monoValue(size: 9, weight: .bold))
                                        .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                                }
                                Text(activeFact.capitalizedFirst)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(QuackTheme.creamText.opacity(0.92))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(QuackTheme.duckOrange.opacity(0.12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(QuackTheme.duckOrange.opacity(0.32), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.quackTouch)
                    } else {
                        Text(activeFact)
                            .font(.caption2)
                            .foregroundStyle(QuackTheme.creamText.opacity(0.6))
                    }
                }
            }
            .padding(14)
        }
    }

    private func cardBackground(tier: VetbookTier) -> some View {
        let foilShift = CGFloat(effectiveTiltX * 0.35 + effectiveTiltY * 0.2)
        return ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            QuackTheme.inkCard,
                            Color(hex: 0x181826),
                            tier.secondaryColor.opacity(0.28)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            HalftoneDotBackground(
                dotColor: tier.accentColor.opacity(0.14),
                spacing: 11,
                dotRadius: 1.2
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            if !reduceMotion {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: max(0, 0.1 + foilShift)),
                                .init(color: QuackTheme.acidCyan.opacity(0.16), location: max(0.05, min(0.9, 0.38 + foilShift))),
                                .init(color: QuackTheme.acidMagenta.opacity(0.15), location: max(0.1, min(0.95, 0.54 + foilShift))),
                                .init(color: QuackTheme.warnYellow.opacity(0.12), location: max(0.15, min(0.98, 0.68 + foilShift))),
                                .init(color: .clear, location: min(1, 0.92 + foilShift))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .blendMode(.screen)
                    .allowsHitTesting(false)
            }

            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [tier.accentColor.opacity(0.72), tier.secondaryColor.opacity(0.45), tier.accentColor.opacity(0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        }
        .shadow(color: tier.accentColor.opacity(0.16), radius: 14, y: 6)
    }

    private var moodStampPill: some View {
        VStack(spacing: 1) {
            Text(mood.stamp)
                .font(QuackTheme.condensedDisplay(size: 13))
            Text(mood.stampSub)
                .font(QuackTheme.monoValue(size: 8, weight: .bold))
        }
        .foregroundStyle(mood.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(mood.color.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(mood.color.opacity(0.75), lineWidth: 1.5)
                )
        )
        .rotationEffect(.degrees(-6))
    }

    private func statMiniChip(label: String, tint: Color) -> some View {
        Text(label)
            .font(QuackTheme.monoValue(size: 10.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            .lineLimit(1)
    }

    private func radarCanvas(attributes: [VetbookAttribute]) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.36
            let count = max(3, attributes.count)

            func vertex(at index: Int, scale: CGFloat) -> CGPoint {
                let angle = -CGFloat.pi / 2 + CGFloat(index) * (2 * .pi / CGFloat(count))
                return CGPoint(
                    x: center.x + cos(angle) * radius * scale,
                    y: center.y + sin(angle) * radius * scale
                )
            }

            // Concentric hex rings
            for ring in [0.33, 0.66, 1.0] {
                var path = Path()
                for i in 0..<count {
                    let pt = vertex(at: i, scale: CGFloat(ring))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                path.closeSubpath()
                context.stroke(path, with: .color(Color.white.opacity(ring == 1.0 ? 0.22 : 0.1)), lineWidth: 1)
            }

            // Spokes + vertex labels
            for i in 0..<count {
                var spoke = Path()
                spoke.move(to: center)
                let tip = vertex(at: i, scale: 1.0)
                spoke.addLine(to: tip)
                context.stroke(spoke, with: .color(Color.white.opacity(0.1)), lineWidth: 1)

                let labelPt = vertex(at: i, scale: 1.24)
                let attr = attributes[i]
                let label = Text(attr.code)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(QuackTheme.creamText.opacity(0.75))
                context.draw(context.resolve(label), at: labelPt, anchor: .center)
            }

            // Stat polygon
            var valuePath = Path()
            var points: [CGPoint] = []
            for (i, attr) in attributes.enumerated() {
                let normalized = CGFloat(max(0.18, Double(attr.value) / 99.0))
                let pt = vertex(at: i, scale: normalized)
                points.append(pt)
                if i == 0 { valuePath.move(to: pt) } else { valuePath.addLine(to: pt) }
            }
            valuePath.closeSubpath()

            context.fill(valuePath, with: .color(QuackTheme.acidCyan.opacity(0.24)))
            context.stroke(valuePath, with: .color(QuackTheme.acidCyan), lineWidth: 2)

            for pt in points {
                let dot = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dot), with: .color(QuackTheme.creamText))
                context.stroke(Path(ellipseIn: dot), with: .color(QuackTheme.acidCyan), lineWidth: 1.5)
            }
        }
    }
}

private extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return String(first).uppercased() + dropFirst()
    }
}
