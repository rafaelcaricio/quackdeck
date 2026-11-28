import SwiftUI

enum TrophyFilterMode: String, CaseIterable, Sendable, Equatable {
    case all = "All"
    case unlocked = "Unlocked"
    case locked = "Locked"
}

struct VetBookTrophiesTabView: View {
    let book: Vetbook

    @State private var searchText: String = ""
    @State private var filterMode: TrophyFilterMode = .all
    @State private var inspectedBadge: VetbookBadge?

    private var allBadges: [VetbookBadge] {
        VetbookAnalytics.badges(for: book)
    }

    private var unlockedCount: Int {
        allBadges.filter(\.isUnlocked).count
    }

    private var filteredBadges: [VetbookBadge] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allBadges.filter { badge in
            switch filterMode {
            case .all: break
            case .unlocked: if !badge.isUnlocked { return false }
            case .locked: if badge.isUnlocked { return false }
            }
            if query.isEmpty { return true }
            return badge.name.lowercased().contains(query)
                || badge.ruleDescription.lowercased().contains(query)
        }
    }

    private var records: [VetbookRecordCartridge] {
        VetbookAnalytics.visibleRecords(from: book)
    }

    var body: some View {
        VStack(spacing: 14) {
            badgesHeader

            filterControls

            if filteredBadges.isEmpty {
                Text("No badges match this filter.")
                    .font(.caption)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .quackInsetCard(cornerRadius: 16)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(filteredBadges) { badge in
                        badgeTile(badge)
                    }
                }
            }

            if !records.isEmpty {
                sensorCartridgesSection
            }
        }
        .onChange(of: filterMode) { _, _ in
            inspectedBadge = nil
        }
        .onChange(of: searchText) { _, _ in
            inspectedBadge = nil
        }
        .sheet(item: $inspectedBadge) { badge in
            badgeDetailSheet(badge)
                .presentationDetents([.height(230)])
                .presentationDragIndicator(.visible)
        }
    }

    private var badgesHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("COLLECTOR BADGES")
                    .font(QuackTheme.condensedDisplay(size: 16))
                    .foregroundStyle(QuackTheme.creamText)
                Text("\(unlockedCount) of \(allBadges.count) unlocked")
                    .font(QuackTheme.monoValue(size: 11, weight: .semibold))
                    .foregroundStyle(QuackTheme.acidCyan)
            }

            Spacer()

            let rareCount = allBadges.filter { $0.isUnlocked && $0.tier == 3 }.count
            Text("RARE ×\(rareCount)")
                .font(QuackTheme.monoValue(size: 11, weight: .bold))
                .foregroundStyle(QuackTheme.acidMagenta)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(QuackTheme.acidMagenta.opacity(0.14))
                        .overlay(Capsule().strokeBorder(QuackTheme.acidMagenta.opacity(0.35), lineWidth: 1))
                )
        }
    }

    private var filterControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.5))
                TextField("Search badges or rules...", text: $searchText)
                    .font(.subheadline)
                    .foregroundStyle(QuackTheme.creamText)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: QuackIcon.close)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .quackInsetCard(cornerRadius: 12)

            HStack(spacing: 6) {
                ForEach(TrophyFilterMode.allCases, id: \.self) { mode in
                    let isSelected = filterMode == mode
                    Button {
                        QuackHaptics.light()
                        filterMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.78))
                            .frame(maxWidth: .infinity, minHeight: QuackTheme.minTouchTarget)
                            .background(Capsule().fill(isSelected ? QuackTheme.duckOrange : QuackTheme.inkCard))
                            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : QuackTheme.subtleBorder, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.quackTouch)
                }
            }
        }
    }

    private func badgeTile(_ badge: VetbookBadge) -> some View {
        let isSelected = inspectedBadge?.key == badge.key
        return Button {
            QuackHaptics.light()
            inspectedBadge = badge
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.1), lineWidth: 2.5)
                        .frame(width: 40, height: 40)

                    if badge.isUnlocked {
                        Circle()
                            .fill(badge.color.opacity(0.18))
                            .overlay(Circle().strokeBorder(badge.color, lineWidth: 2))
                            .frame(width: 40, height: 40)
                    } else {
                        Circle()
                            .trim(from: 0, to: CGFloat(max(0.04, badge.progress)))
                            .stroke(badge.color.opacity(0.75), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 40, height: 40)
                    }

                    Text(badge.glyph)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(badge.isUnlocked ? badge.color : QuackTheme.creamText.opacity(0.45))
                }

                Text(badge.name)
                    .font(.system(size: 11, weight: badge.isUnlocked ? .bold : .medium))
                    .foregroundStyle(badge.isUnlocked ? QuackTheme.creamText : QuackTheme.creamText.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(badge.isUnlocked ? tierStars(badge.tier) : badge.progressText)
                    .font(QuackTheme.monoValue(size: 9, weight: .semibold))
                    .foregroundStyle(badge.isUnlocked ? badge.color : QuackTheme.creamText.opacity(0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(badge.isUnlocked ? badge.color.opacity(0.08) : QuackTheme.inkCard.opacity(0.85))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isSelected ? QuackTheme.acidCyan : (badge.isUnlocked ? badge.color.opacity(0.45) : QuackTheme.cardBorder),
                                lineWidth: isSelected ? 1.5 : 1
                            )
                    )
            )
        }
        .buttonStyle(.quackTouch)
        .accessibilityLabel("\(badge.name), \(badge.isUnlocked ? "unlocked" : "locked, \(badge.progressText)")")
    }

    private func badgeDetailSheet(_ badge: VetbookBadge) -> some View {
        ZStack {
            QuackTheme.inkBg.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text(badge.glyph)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(badge.color)
                        .frame(width: 48, height: 48)
                        .background(
                            Circle()
                                .fill(badge.color.opacity(0.16))
                                .overlay(Circle().strokeBorder(badge.color.opacity(0.5), lineWidth: 1.5))
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(badge.name)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(QuackTheme.creamText)
                            Text(badge.isUnlocked ? "UNLOCKED" : "IN PROGRESS")
                                .font(QuackTheme.monoValue(size: 10, weight: .bold))
                                .foregroundStyle(QuackTheme.inkBg)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(badge.isUnlocked ? QuackTheme.okGreen : QuackTheme.warnYellow))
                        }

                        Text("Tier \(tierStars(badge.tier))")
                            .font(QuackTheme.monoValue(size: 11, weight: .semibold))
                            .foregroundStyle(badge.color)
                    }

                    Spacer(minLength: 0)
                }

                Text(badge.ruleDescription)
                    .font(.subheadline)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Progress")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.65))
                        Spacer()
                        Text(badge.progressText)
                            .font(QuackTheme.monoValue(size: 12, weight: .bold))
                            .foregroundStyle(badge.color)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule()
                                .fill(badge.color)
                                .frame(width: max(4, geo.size.width * CGFloat(badge.progress)))
                        }
                    }
                    .frame(height: 8)
                }

                Spacer(minLength: 0)
            }
            .padding(20)
        }
        .preferredColorScheme(.dark)
    }

    private var sensorCartridgesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SENSOR RECORD CARTRIDGES")
                .font(QuackTheme.condensedDisplay(size: 14))
                .foregroundStyle(QuackTheme.creamText.opacity(0.85))

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(records) { rec in
                    let accent = Color(hex: rec.accentHex)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Rectangle()
                                .fill(accent)
                                .frame(width: 3, height: 11)
                            Text(rec.title)
                                .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                                .foregroundStyle(QuackTheme.creamText.opacity(0.65))
                                .lineLimit(1)
                        }
                        Text(rec.valueText)
                            .font(QuackTheme.monoValue(size: 16, weight: .bold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(rec.detailText)
                            .font(.caption2)
                            .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                            .lineLimit(1)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .quackInsetCard(cornerRadius: 14, borderColor: accent.opacity(0.28))
                }
            }
        }
    }

    private func tierStars(_ tier: Int) -> String {
        String(repeating: "★", count: max(1, min(3, tier)))
    }
}
