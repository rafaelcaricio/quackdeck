import SwiftUI

struct VetBookView: View {
    let appState: AppState
    let isSheet: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var isCardStudioPresented: Bool = false
    @State private var isHoloExpandedOnXRay: Bool = false

    private var context: ActiveVetbookContext {
        appState.activeVetbookContext
    }

    var body: some View {
        @Bindable var bindableState = appState
        let ctx = context

        ZStack(alignment: .top) {
            QuackTheme.inkBg.ignoresSafeArea()

            HalftoneDotBackground()
                .frame(height: 190)
                .ignoresSafeArea(edges: .top)

            VStack(spacing: 12) {
                headerBar(context: ctx)

                if let book = ctx.book {
                    GeometryReader { geo in
                        if geo.size.width >= 680 {
                            landscapeSplitBody(context: ctx, book: book, subtab: $bindableState.selectedVetbookSubtab)
                        } else {
                            portraitBody(context: ctx, book: book, subtab: $bindableState.selectedVetbookSubtab)
                        }
                    }
                } else {
                    emptyOrUnsupportedState(context: ctx)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, isSheet ? 12 : 8)
        }
        .sheet(isPresented: $isCardStudioPresented) {
            if let book = context.book {
                VetBookCardStudioSheet(appState: appState, context: context, book: book)
            }
        }
    }

    // MARK: - Top Bar (Duck Switcher + Status + Card Studio)

    private func headerBar(context: ActiveVetbookContext) -> some View {
        let options = appState.vetbookDuckOptions

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(options) { opt in
                        Button {
                            QuackHaptics.light()
                            appState.selectedVetbookRobotId = opt.robotId
                        } label: {
                            HStack {
                                Text(opt.isActive ? "\(opt.name) (Active)" : opt.name)
                                if opt.robotId == context.robotId {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(context.isLive ? QuackTheme.okGreen : (context.isDemo ? QuackTheme.acidCyan : QuackTheme.warnYellow))
                            .frame(width: 8, height: 8)

                        Text(context.duckName.uppercased())
                            .font(QuackTheme.condensedDisplay(size: 18))
                            .foregroundStyle(QuackTheme.creamText)
                            .lineLimit(1)

                        if options.count > 1 {
                            Image(systemName: QuackIcon.chevronDown)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(QuackTheme.creamText.opacity(0.65))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(Capsule().fill(QuackTheme.inkCard))
                    .overlay(Capsule().strokeBorder(QuackTheme.subtleBorder, lineWidth: 1))
                }
                .disabled(options.count <= 1)

                Spacer(minLength: 4)

                if context.isLive || context.isDemo {
                    Button {
                        QuackHaptics.light()
                        Task { await appState.refreshVetbook() }
                    } label: {
                        Image(systemName: QuackIcon.refresh)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.85))
                            .rotationEffect(.degrees(appState.isRefreshingVetbook ? 180 : 0))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(QuackTheme.inkCard))
                            .overlay(Circle().strokeBorder(QuackTheme.subtleBorder, lineWidth: 1))
                    }
                    .buttonStyle(.quackTouch)
                    .accessibilityLabel("Refresh Vet Book")
                }

                if context.book != nil {
                    Button {
                        QuackHaptics.light()
                        isCardStudioPresented = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: QuackIcon.cardStudio)
                                .font(.system(size: 13, weight: .bold))
                            Text("Card")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(QuackTheme.inkSurface)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(Capsule().fill(QuackTheme.duckOrange))
                    }
                    .buttonStyle(.quackTouch)
                    .accessibilityLabel("Open Shareable Card Studio")
                }

                if isSheet {
                    Button {
                        QuackHaptics.light()
                        appState.isLandscapeVetbookPresented = false
                        dismiss()
                    } label: {
                        Image(systemName: QuackIcon.close)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(QuackTheme.creamText)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(QuackTheme.inkCard))
                            .overlay(Circle().strokeBorder(QuackTheme.subtleBorder, lineWidth: 1))
                    }
                    .buttonStyle(.quackTouch)
                    .accessibilityLabel("Close Vet Book")
                }
            }

            if context.book != nil && !context.isLive && !context.isDemo {
                HStack(spacing: 6) {
                    Circle().fill(QuackTheme.warnYellow).frame(width: 6, height: 6)
                    let dateLabel = context.fetchedAt.map { VetbookAnalytics.formatShortDate($0) } ?? "saved copy"
                    Text("OFFLINE · CACHED \(dateLabel.uppercased())")
                        .font(QuackTheme.monoValue(size: 10, weight: .bold))
                        .foregroundStyle(QuackTheme.warnYellow)
                    if !context.pendingNotes.isEmpty {
                        Text("· \(VetbookAnalytics.plural(context.pendingNotes.count, singular: "note pending").uppercased())")
                            .font(QuackTheme.monoValue(size: 10, weight: .bold))
                            .foregroundStyle(QuackTheme.duckOrange)
                    }
                }
            }
        }
    }

    // MARK: - Portrait & Landscape Split Content

    private func portraitBody(
        context: ActiveVetbookContext,
        book: Vetbook,
        subtab: Binding<VetbookSubtab>
    ) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                if subtab.wrappedValue == .xray && !isHoloExpandedOnXRay {
                    compactIdentityStrip(context: context, book: book)
                } else {
                    VStack(spacing: 6) {
                        HoloCollectorCardView(
                            duckName: context.duckName,
                            robotId: context.robotId ?? "microduck",
                            book: book,
                            isCompact: false
                        )
                        if subtab.wrappedValue == .xray {
                            Button {
                                QuackHaptics.light()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isHoloExpandedOnXRay = false
                                }
                            } label: {
                                Text("Collapse Card ▴")
                                    .font(QuackTheme.monoValue(size: 10, weight: .bold))
                                    .foregroundStyle(QuackTheme.creamText.opacity(0.68))
                                    .frame(maxWidth: .infinity, minHeight: QuackTheme.minTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.quackTouch)
                        }
                    }
                }

                modeKeysBar(selection: subtab, book: book)

                subtabContent(context: context, book: book, subtab: subtab.wrappedValue)
            }
            .padding(.bottom, 20)
        }
        .refreshable {
            await appState.refreshVetbook()
        }
    }

    private func compactIdentityStrip(context: ActiveVetbookContext, book: Vetbook) -> some View {
        let ratings = VetbookAnalytics.ratings(for: book)
        let mood = VetbookAnalytics.mood(for: book)
        let tier = ratings.tier
        let awakeHours = book.life.powered_s / 3600.0
        let ageText = awakeHours < 1
            ? String(format: "%.0fm awake", book.life.powered_s / 60.0)
            : String(format: "%.1fh awake", awakeHours)

        return Button {
            QuackHaptics.light()
            withAnimation(.easeInOut(duration: 0.2)) {
                isHoloExpandedOnXRay = true
            }
        } label: {
            HStack(spacing: 10) {
                VStack(spacing: 1) {
                    Text("\(ratings.overall)")
                        .font(QuackTheme.monoValue(size: 15, weight: .bold))
                        .foregroundStyle(tier.accentColor)
                    Text(ratings.position)
                        .font(QuackTheme.monoValue(size: 8.5, weight: .bold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.7))
                }
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.36))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tier.accentColor.opacity(0.45), lineWidth: 1))
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(tier.displayLabel)
                            .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                            .foregroundStyle(tier.accentColor)
                        Text("· \(ageText) · \(VetbookAnalytics.formatDistance(book.life.distance_m))")
                            .font(QuackTheme.monoValue(size: 10.5, weight: .medium))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.68))
                            .lineLimit(1)
                    }
                    Text(mood.subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.88))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text(mood.stamp)
                    .font(QuackTheme.condensedDisplay(size: 11))
                    .foregroundStyle(mood.color)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(mood.color.opacity(0.14))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(mood.color.opacity(0.7), lineWidth: 1.2))
                    )

                Image(systemName: QuackIcon.chevronDown)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.6))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [QuackTheme.inkCard, Color(hex: 0x191929), tier.secondaryColor.opacity(0.2)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(tier.accentColor.opacity(0.48), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.quackTouch)
        .accessibilityLabel("\(context.duckName), rating \(ratings.overall), \(tier.displayLabel), \(mood.title)")
        .accessibilityHint("Expands collector card")
    }

    private func landscapeSplitBody(
        context: ActiveVetbookContext,
        book: Vetbook,
        subtab: Binding<VetbookSubtab>
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 10) {
                HoloCollectorCardView(
                    duckName: context.duckName,
                    robotId: context.robotId ?? "microduck",
                    book: book,
                    isCompact: true
                )

                Text(VetbookAnalytics.deriveFacts(book).first ?? "Tap Holo card to view 6-axis radar.")
                    .font(.caption)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.68))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .quackInsetCard(cornerRadius: 14)

                Spacer(minLength: 0)
            }
            .frame(width: 320)

            VStack(spacing: 10) {
                modeKeysBar(selection: subtab, book: book)

                ScrollView(showsIndicators: false) {
                    subtabContent(context: context, book: book, subtab: subtab.wrappedValue)
                        .padding(.bottom, 16)
                }
            }
        }
    }

    // MARK: - 4 Hardware Mode Keys

    private func modeKeysBar(selection: Binding<VetbookSubtab>, book: Vetbook) -> some View {
        let unlocked = VetbookAnalytics.badges(for: book).filter(\.isUnlocked).count
        let hasTrips = VetbookAnalytics.totalTrips(in: book) > 0

        return HStack(spacing: 6) {
            ForEach(VetbookSubtab.allCases, id: \.self) { tab in
                let isSelected = selection.wrappedValue == tab
                let badgeText: String? = {
                    switch tab {
                    case .xray: return hasTrips ? "!" : nil
                    case .trophies: return "\(unlocked)"
                    case .log:
                        let count = book.events.count + context.pendingNotes.count
                        return count > 0 ? "\(count)" : nil
                    case .life: return nil
                    }
                }()

                Button {
                    QuackHaptics.light()
                    selection.wrappedValue = tab
                } label: {
                    HStack(spacing: 4) {
                        Text(tab.title)
                            .font(QuackTheme.monoValue(size: 11.5, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        if let badgeText {
                            Text(badgeText)
                                .font(QuackTheme.monoValue(size: 9.5, weight: .black))
                                .foregroundStyle(tab == .xray && hasTrips ? QuackTheme.inkBg : (isSelected ? QuackTheme.inkSurface : QuackTheme.acidCyan))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule().fill(
                                        tab == .xray && hasTrips
                                            ? QuackTheme.dangerRed
                                            : (isSelected ? QuackTheme.creamText.opacity(0.28) : Color.white.opacity(0.1))
                                    )
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .frame(height: QuackTheme.minTouchTarget)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? QuackTheme.duckOrange : QuackTheme.inkCard)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(isSelected ? Color.clear : QuackTheme.subtleBorder, lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.quackTouch)
            }
        }
    }

    @ViewBuilder
    private func subtabContent(
        context: ActiveVetbookContext,
        book: Vetbook,
        subtab: VetbookSubtab
    ) -> some View {
        switch subtab {
        case .xray:
            VetBookXRayTabView(appState: appState, context: context, book: book)
        case .life:
            VetBookLifeTabView(book: book)
        case .trophies:
            VetBookTrophiesTabView(book: book)
        case .log:
            VetBookLogTabView(appState: appState, context: context, book: book)
        }
    }

    // MARK: - Empty / Unsupported States

    private func emptyOrUnsupportedState(context: ActiveVetbookContext) -> some View {
        VStack(spacing: 14) {
            Spacer(minLength: 20)

            PixelDuckHeadView(
                moodKey: "egg",
                paletteMode: .fullColor,
                isAnimated: true,
                size: CGSize(width: 112, height: 80)
            )

            Text(context.isUnsupported ? "VET BOOK UNAVAILABLE" : "NO VET BOOK YET")
                .font(QuackTheme.condensedDisplay(size: 22))
                .foregroundStyle(QuackTheme.creamText)

            Text(
                context.isUnsupported
                    ? "\(context.duckName) is running daemon firmware older than API v42, which does not expose robot.vetbook yet."
                    : "Connect to a Microduck to download its lifetime Vet Book, or turn on Offline Demo Mode in Ducks to explore a full record."
            )
            .font(.subheadline)
            .foregroundStyle(QuackTheme.creamText.opacity(0.68))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)

            if !context.isUnsupported {
                HStack(spacing: 10) {
                    Button {
                        QuackHaptics.light()
                        if isSheet {
                            appState.pendingOpenDucksAfterVetbookDismiss = true
                            appState.isLandscapeVetbookPresented = false
                            dismiss()
                        } else {
                            appState.isDucksSheetPresented = true
                        }
                    } label: {
                        Text("Open Ducks")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(QuackTheme.inkSurface)
                            .padding(.horizontal, 18)
                            .frame(height: 44)
                            .background(Capsule().fill(QuackTheme.duckOrange))
                    }
                    .buttonStyle(.quackTouch)

                    Button {
                        QuackHaptics.light()
                        appState.startDemoMode(startWalking: true)
                    } label: {
                        Text("Try Demo Mode")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(QuackTheme.acidCyan)
                            .padding(.horizontal, 18)
                            .frame(height: 44)
                            .background(Capsule().fill(QuackTheme.acidCyan.opacity(0.14)))
                    }
                    .buttonStyle(.quackTouch)
                }
            }

            Spacer(minLength: 20)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .quackInsetCard(cornerRadius: 22)
        .padding(.bottom, 16)
    }
}
