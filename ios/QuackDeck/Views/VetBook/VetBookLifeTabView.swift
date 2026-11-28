import SwiftUI

struct VetBookLifeTabView: View {
    let book: Vetbook

    private var life: VetbookLife { book.life }

    private var timeSlices: [(label: String, seconds: Double, color: Color)] {
        // Mutually exclusive gait partition (`robotd` counts `in_hands_s` / `fallen_s` separately).
        let gaitTracked = life.walking_s + life.standing_s + life.sitting_s
        let other = max(0, life.powered_s - gaitTracked)
        return [
            ("Walk", life.walking_s, QuackTheme.okGreen),
            ("Stand", life.standing_s, QuackTheme.acidCyan),
            ("Sit", life.sitting_s, QuackTheme.duckOrange),
            ("Other powered", other, Color.white.opacity(0.24))
        ]
    }

    var body: some View {
        VStack(spacing: 12) {
            timeTapeCard

            splitFlapGrid

            careAndFallsRow

            if !life.skills.isEmpty {
                skillsRibbonCard
            }

            hardwareVitalsCard
        }
    }

    // MARK: - Life Time Tape

    private var timeTapeCard: some View {
        let total = max(1.0, timeSlices.reduce(0) { $0 + $1.seconds })
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LIFE TIME TAPE")
                    .font(QuackTheme.condensedDisplay(size: 14))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.85))
                Spacer()
                Text("\(VetbookAnalytics.formatDuration(life.powered_s)) POWERED")
                    .font(QuackTheme.monoValue(size: 11, weight: .bold))
                    .foregroundStyle(QuackTheme.acidCyan)
            }

            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(timeSlices.enumerated()), id: \.offset) { _, slice in
                        let frac = max(0, slice.seconds / total)
                        if frac > 0.005 {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(slice.color)
                                .frame(width: max(4, geo.size.width * frac - 2))
                        }
                    }
                }
            }
            .frame(height: 14)

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: 6
            ) {
                ForEach(Array(timeSlices.enumerated()), id: \.offset) { _, slice in
                    HStack(spacing: 5) {
                        Circle().fill(slice.color).frame(width: 7, height: 7)
                        Text(slice.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                        Spacer()
                        Text(VetbookAnalytics.formatDuration(slice.seconds))
                            .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                            .foregroundStyle(QuackTheme.creamText)
                    }
                }
            }
        }
        .padding(14)
        .quackInsetCard(cornerRadius: 18)
    }

    // MARK: - 2x2 Split-Flap Mono Counters

    private var splitFlapGrid: some View {
        let turns = VetbookAnalytics.turns(
            VetbookWear(travel_rad: life.turned_rad)
        )
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
            spacing: 10
        ) {
            splitFlapTile(
                title: "DISTANCE",
                value: VetbookAnalytics.formatDistance(life.distance_m),
                sub: "\(life.walk_streak_text)",
                accent: QuackTheme.acidCyan
            )
            splitFlapTile(
                title: "YAW TURNED",
                value: "\(Int(turns.rounded()).formatted()) rev",
                sub: String(format: "%.0f rad total", life.turned_rad),
                accent: QuackTheme.duckOrange
            )
            splitFlapTile(
                title: "TORQUE ON",
                value: VetbookAnalytics.formatDuration(life.torqued_s),
                sub: "\(VetbookAnalytics.plural(life.wake_ups, singular: "wake-up")) · \(VetbookAnalytics.plural(life.sit_downs, singular: "sit"))",
                accent: QuackTheme.okGreen
            )
            splitFlapTile(
                title: "BOOTS / CHARGES",
                value: "\(life.boots) / \(life.charges)",
                sub: "\(VetbookAnalytics.plural(life.power_offs, singular: "clean power-off"))",
                accent: QuackTheme.warnYellow
            )
        }
    }

    private func splitFlapTile(title: String, value: String, sub: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(QuackTheme.monoValue(size: 10, weight: .bold))
                .foregroundStyle(QuackTheme.creamText.opacity(0.55))

            Text(value)
                .font(QuackTheme.monoValue(size: 20, weight: .bold))
                .foregroundStyle(accent)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(sub)
                .font(.caption2)
                .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quackInsetCard(cornerRadius: 16)
    }

    // MARK: - Held & Fallen Pills

    private var careAndFallsRow: some View {
        let softPct = life.falls > 0
            ? String(format: "%.0f%% soft", 100.0 * Double(life.soft_landings) / Double(life.falls))
            : "0 falls"
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("HELD & CARE")
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .foregroundStyle(QuackTheme.acidMagenta)
                Text("\(VetbookAnalytics.plural(life.pickups, singular: "pickup")) · \(VetbookAnalytics.formatDuration(life.in_hands_s)) held")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(QuackTheme.creamText)
                Text("\(VetbookAnalytics.plural(life.pets, singular: "pet")) · \(VetbookAnalytics.plural(life.ground_picks, singular: "ground pick")) · \(VetbookAnalytics.plural(life.songs, singular: "song"))")
                    .font(.caption2)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.62))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .quackInsetCard(cornerRadius: 16, borderColor: QuackTheme.acidMagenta.opacity(0.28))

            VStack(alignment: .leading, spacing: 3) {
                Text("TUMBLES")
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .foregroundStyle(QuackTheme.warnYellow)
                Text("\(VetbookAnalytics.plural(life.falls, singular: "fall")) · \(VetbookAnalytics.formatDuration(life.fallen_s)) down")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(QuackTheme.creamText)
                Text("\(VetbookAnalytics.plural(life.soft_landings, singular: "soft landing")) (\(softPct))")
                    .font(.caption2)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.62))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .quackInsetCard(cornerRadius: 16, borderColor: QuackTheme.warnYellow.opacity(0.28))
        }
    }

    // MARK: - Skills Ribbon

    private var skillsRibbonCard: some View {
        let sorted = life.skills.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SKILLS & EMOTIONS USED")
                    .font(QuackTheme.condensedDisplay(size: 14))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.85))
                Spacer()
                Text("\(sorted.reduce(0) { $0 + $1.value }) total")
                    .font(QuackTheme.monoValue(size: 11, weight: .bold))
                    .foregroundStyle(QuackTheme.duckOrange)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(sorted.enumerated()), id: \.element.key) { idx, entry in
                        let isTop = idx == 0
                        HStack(spacing: 5) {
                            if isTop {
                                Image(systemName: "crown.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(QuackTheme.warnYellow)
                            }
                            Text(MicroduckEmotions.displayLabel(for: entry.key))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(QuackTheme.creamText)
                            Text("×\(entry.value)")
                                .font(QuackTheme.monoValue(size: 11, weight: .bold))
                                .foregroundStyle(isTop ? QuackTheme.warnYellow : QuackTheme.acidCyan)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(isTop ? QuackTheme.warnYellow.opacity(0.14) : Color.white.opacity(0.06))
                                .overlay(
                                    Capsule().strokeBorder(isTop ? QuackTheme.warnYellow.opacity(0.45) : Color.clear, lineWidth: 1)
                                )
                        )
                    }
                }
            }
        }
        .padding(14)
        .quackInsetCard(cornerRadius: 18)
    }

    // MARK: - Hardware Vitals

    private var hardwareVitalsCard: some View {
        let throttled = life.tallies[VetbookKey.throttledS] ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Text("HARDWARE VITALS & DIAGNOSTICS")
                .font(QuackTheme.condensedDisplay(size: 14))
                .foregroundStyle(QuackTheme.creamText.opacity(0.85))

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                vitalRow(
                    label: "Peak Motor",
                    value: life.hottest_motor_c > 0 ? String(format: "%.1f °C", life.hottest_motor_c) : "—"
                )
                vitalRow(
                    label: "Peak CPU",
                    value: life.hottest_cpu_c > 0 ? String(format: "%.1f °C", life.hottest_cpu_c) : "—"
                )
                vitalRow(
                    label: "Pack Low / High",
                    value: "\(VetbookAnalytics.formatPackVoltage(life.lowest_volts)) / \(VetbookAnalytics.formatPackVoltage(life.highest_volts))"
                )
                vitalRow(
                    label: "Bus Drops / Missed",
                    value: "\(life.bus_drops) / \(life.missed_ticks)"
                )
                vitalRow(
                    label: "Software Updates",
                    value: "\(life.updates) · Starts \(life.starts)"
                )
                vitalRow(
                    label: "CPU Throttled",
                    value: VetbookAnalytics.formatDuration(throttled)
                )
            }
        }
        .padding(14)
        .quackInsetCard(cornerRadius: 18)
    }

    private func vitalRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(QuackTheme.creamText.opacity(0.55))
            Text(value)
                .font(QuackTheme.monoValue(size: 12, weight: .bold))
                .foregroundStyle(QuackTheme.creamText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
    }
}

private extension VetbookLife {
    var walk_streak_text: String {
        if let streak = highs[VetbookKey.walkStreakM], streak > 0 {
            return "Best streak \(VetbookAnalytics.formatDistance(streak))"
        }
        return VetbookAnalytics.plural(stand_ups, singular: "stand-up")
    }
}
