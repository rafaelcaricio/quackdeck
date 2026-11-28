import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum VetbookCardSkin: String, CaseIterable, Sendable, Equatable {
    case holoFifa = "Holo FIFA"
    case receipt = "Receipt"
    case gameboy = "Game Boy"
    case passport = "Passport"
    case polaroid = "Polaroid"
}

enum VetbookCardAspect: String, CaseIterable, Sendable, Equatable {
    case wide = "Wide 1200×630"
    case story = "Story 9:16"

    var logicalSize: CGSize {
        switch self {
        case .wide: return CGSize(width: 600, height: 315)
        case .story: return CGSize(width: 360, height: 640)
        }
    }

    var renderScale: CGFloat {
        switch self {
        case .wide: return 2.0 // 1200x630 px
        case .story: return 3.0 // 1080x1920 px
        }
    }
}

struct RenderedVetbookCard: Transferable {
    let data: Data
    let filename: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            item.data
        }
        .suggestedFileName { item in
            item.filename
        }
    }
}

struct VetBookCardStudioSheet: View {
    let appState: AppState
    let context: ActiveVetbookContext
    let book: Vetbook

    @Environment(\.dismiss) private var dismiss
    @State private var snapshotBook: Vetbook
    @State private var skin: VetbookCardSkin = .holoFifa
    @State private var aspect: VetbookCardAspect = .wide
    @State private var renderedCard: RenderedVetbookCard?
    @State private var copiedFeedback: Bool = false

    // Optional Hugging Face share state
    @State private var accountStatus: AccountStatusResult?
    @State private var isListedInGallery: Bool = false
    @State private var isPublishingPublic: Bool = false
    @State private var publicShareResult: VetbookShareResult?
    @State private var publicShareError: String?

    init(appState: AppState, context: ActiveVetbookContext, book: Vetbook) {
        self.appState = appState
        self.context = context
        self.book = book
        _snapshotBook = State(initialValue: book)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                QuackTheme.inkBg.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        aspectPicker

                        if book != snapshotBook {
                            syncLatestSnapshotBanner
                        }

                        previewStage

                        skinPicker

                        localShareButtons

                        publicHfShareSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Card Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundStyle(QuackTheme.duckOrange)
                    .fontWeight(.semibold)
                }
            }
            .task {
                renderCurrentCard()
                if context.isLive {
                    accountStatus = await appState.fetchAccountStatus()
                }
            }
            .onChange(of: skin) { _, _ in renderCurrentCard() }
            .onChange(of: aspect) { _, _ in renderCurrentCard() }
            .onChange(of: snapshotBook) { _, _ in renderCurrentCard() }
        }
        .preferredColorScheme(.dark)
    }

    private var syncLatestSnapshotBanner: some View {
        Button {
            QuackHaptics.light()
            snapshotBook = book
        } label: {
            HStack(spacing: 8) {
                Image(systemName: QuackIcon.refresh)
                    .font(.system(size: 12, weight: .bold))
                Text("New live stats recorded · Tap to update card snapshot")
                    .font(.caption.weight(.semibold))
                Spacer()
            }
            .foregroundStyle(QuackTheme.acidCyan)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(QuackTheme.acidCyan.opacity(0.12)))
        }
        .buttonStyle(.quackTouch)
    }

    // MARK: - Pickers & Live Preview (drawn from exact snapshotBook)

    private var aspectPicker: some View {
        HStack(spacing: 6) {
            ForEach(VetbookCardAspect.allCases, id: \.self) { candidate in
                let isSelected = aspect == candidate
                Button {
                    QuackHaptics.light()
                    aspect = candidate
                } label: {
                    Text(candidate.rawValue)
                        .font(QuackTheme.monoValue(size: 11.5, weight: .bold))
                        .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(isSelected ? QuackTheme.acidCyan : QuackTheme.inkCard))
                        .overlay(Capsule().strokeBorder(isSelected ? Color.clear : QuackTheme.subtleBorder, lineWidth: 1))
                }
                .buttonStyle(.quackTouch)
            }
        }
    }

    private var previewStage: some View {
        let logical = aspect.logicalSize
        let ratio = logical.width / logical.height

        return GeometryReader { geo in
            let availW = geo.size.width
            let availH = geo.size.height
            let fitScale = min(availW / logical.width, availH / logical.height)

            VetbookShareCardCanvas(
                skin: skin,
                aspect: aspect,
                duckName: context.duckName,
                robotId: context.robotId ?? "microduck",
                book: snapshotBook
            )
            .frame(width: logical.width, height: logical.height)
            .scaleEffect(fitScale, anchor: .center)
            .frame(width: availW, height: availH)
        }
        .aspectRatio(aspect == .wide ? ratio : (360.0 / 480.0), contentMode: .fit)
        .frame(maxHeight: aspect == .wide ? 220 : 420)
        .frame(maxWidth: .infinity)
        .padding(10)
        .quackInsetCard(cornerRadius: 20)
    }

    private var skinPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VetbookCardSkin.allCases, id: \.self) { candidate in
                    let isSelected = skin == candidate
                    Button {
                        QuackHaptics.light()
                        skin = candidate
                    } label: {
                        Text(candidate.rawValue)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.8))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(isSelected ? QuackTheme.duckOrange : QuackTheme.inkCard))
                            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : QuackTheme.subtleBorder, lineWidth: 1))
                    }
                    .buttonStyle(.quackTouch)
                }
            }
        }
    }

    // MARK: - Local PNG Share & Copy

    private var localShareButtons: some View {
        HStack(spacing: 10) {
            if let renderedCard {
                ShareLink(
                    item: renderedCard,
                    preview: SharePreview("\(context.duckName) · \(skin.rawValue)", image: Image(uiImage: UIImage(data: renderedCard.data) ?? UIImage()))
                ) {
                    HStack(spacing: 7) {
                        Image(systemName: QuackIcon.share)
                            .font(.system(size: 15, weight: .bold))
                        Text("Share Card PNG")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(QuackTheme.inkSurface)
                    .frame(maxWidth: .infinity)
                    .frame(height: QuackTheme.secondaryButtonHeight)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(QuackTheme.duckOrange))
                }
                .buttonStyle(.quackTouch)
            }

            Button {
                guard let data = renderedCard?.data, let image = UIImage(data: data) else { return }
                UIPasteboard.general.image = image
                QuackHaptics.success()
                copiedFeedback = true
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    copiedFeedback = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: copiedFeedback ? QuackIcon.statusSuccess : QuackIcon.copy)
                        .font(.system(size: 15, weight: .semibold))
                    Text(copiedFeedback ? "Copied" : "Copy")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(QuackTheme.acidCyan)
                .padding(.horizontal, 18)
                .frame(height: QuackTheme.secondaryButtonHeight)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(QuackTheme.acidCyan.opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(QuackTheme.acidCyan.opacity(0.4), lineWidth: 1))
                )
            }
            .buttonStyle(.quackTouch)
            .disabled(renderedCard == nil)
        }
    }

    // MARK: - Optional Hugging Face Share (when updaterd + signed-in)

    @ViewBuilder
    private var publicHfShareSection: some View {
        if context.isLive, let account = accountStatus?.account {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HUGGING FACE PUBLIC BOOK")
                            .font(QuackTheme.condensedDisplay(size: 13))
                            .foregroundStyle(QuackTheme.creamText)
                        Text("Signed in as @\(account.username)")
                            .font(QuackTheme.monoValue(size: 10.5, weight: .medium))
                            .foregroundStyle(QuackTheme.acidCyan)
                    }
                    Spacer()
                }

                Toggle("List in Vet Book Gallery", isOn: $isListedInGallery)
                    .font(.subheadline.weight(.medium))
                    .tint(QuackTheme.duckOrange)

                Button {
                    publishToHuggingFace()
                } label: {
                    HStack(spacing: 8) {
                        if isPublishingPublic {
                            ProgressView().controlSize(.small).tint(QuackTheme.inkSurface)
                        } else {
                            Image(systemName: "globe")
                                .font(.system(size: 14, weight: .bold))
                        }
                        Text(isPublishingPublic ? "Publishing..." : "Publish Public Link")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(QuackTheme.inkSurface)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(QuackTheme.acidCyan))
                }
                .buttonStyle(.quackTouch)
                .disabled(isPublishingPublic)

                if let publicShareResult {
                    HStack(spacing: 12) {
                        if let qr = makeQRCode(from: publicShareResult.url) {
                            Image(uiImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 68, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(publicShareResult.dataset)
                                .font(QuackTheme.monoValue(size: 11, weight: .bold))
                                .foregroundStyle(QuackTheme.okGreen)
                            Text(publicShareResult.url)
                                .font(.caption2)
                                .foregroundStyle(QuackTheme.creamText.opacity(0.75))
                                .lineLimit(2)
                            if let shareUrl = URL(string: publicShareResult.url) {
                                ShareLink(item: shareUrl) {
                                    Text("Share Public URL")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(QuackTheme.duckOrange)
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))
                }

                if let publicShareError {
                    Text(publicShareError)
                        .font(.caption2)
                        .foregroundStyle(QuackTheme.dangerRed)
                }
            }
            .padding(14)
            .quackInsetCard(cornerRadius: 18)
        } else {
            Text(context.isDemo
                 ? "Shareable PNG works offline. Connect a signed-in robot for public Hugging Face Vet Book links."
                 : "Shareable Card Studio PNG works completely offline without requiring a cloud account.")
                .font(.caption2)
                .foregroundStyle(QuackTheme.creamText.opacity(0.5))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
        }
    }

    @MainActor
    private func renderCurrentCard() {
        let logical = aspect.logicalSize
        let view = VetbookShareCardCanvas(
            skin: skin,
            aspect: aspect,
            duckName: context.duckName,
            robotId: context.robotId ?? "microduck",
            book: snapshotBook
        )
        .frame(width: logical.width, height: logical.height)

        let renderer = ImageRenderer(content: view)
        renderer.scale = aspect.renderScale
        if let image = renderer.uiImage, let data = image.pngData() {
            let safeName = context.duckName
                .lowercased()
                .replacingOccurrences(of: " ", with: "-")
            renderedCard = RenderedVetbookCard(
                data: data,
                filename: "\(safeName)-vetbook-\(skin.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")).png"
            )
        } else {
            renderedCard = nil
        }
    }

    private func publishToHuggingFace() {
        guard !isPublishingPublic else { return }
        isPublishingPublic = true
        publicShareError = nil
        Task {
            do {
                let res = try await appState.shareVetbookPublic(listed: isListedInGallery)
                publicShareResult = res
                QuackHaptics.success()
            } catch {
                publicShareError = error.localizedDescription
                QuackHaptics.error()
            }
            isPublishingPublic = false
        }
    }

    private func makeQRCode(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let ciContext = CIContext()
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        guard let cg = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - 5 Renderable Collectible Card Skins

struct VetbookShareCardCanvas: View {
    let skin: VetbookCardSkin
    let aspect: VetbookCardAspect
    let duckName: String
    let robotId: String
    let book: Vetbook

    private var ratings: VetbookRatings { VetbookAnalytics.ratings(for: book) }
    private var mood: VetbookMood { VetbookAnalytics.mood(for: book) }
    private var unlockedBadges: [VetbookBadge] { VetbookAnalytics.badges(for: book).filter(\.isUnlocked) }
    private var topFact: String {
        VetbookAnalytics.deriveFacts(book).first ?? "\(VetbookAnalytics.formatDistance(book.life.distance_m)) logged"
    }

    private var ageText: String {
        let h = book.life.powered_s / 3600.0
        return h < 1 ? String(format: "%.0fm", book.life.powered_s / 60.0) : String(format: "%.1f h", h)
    }

    var body: some View {
        Group {
            switch skin {
            case .holoFifa:
                holoFifaCard
            case .receipt:
                receiptCard
            case .gameboy:
                gameboyCard
            case .passport:
                passportCard
            case .polaroid:
                polaroidCard
            }
        }
        .clipped()
    }

    // 1. Holo FIFA Skin (uses bespoke 3D Collector Microduck render)
    private var holoFifaCard: some View {
        let tier = ratings.tier
        let isStory = aspect == .story

        return ZStack {
            LinearGradient(
                colors: [Color(hex: 0x0b0b12), Color(hex: 0x161626), tier.secondaryColor.opacity(0.45)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            HalftoneDotBackground(dotColor: tier.accentColor.opacity(0.18), spacing: 14, dotRadius: 1.5)

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.15),
                    .init(color: QuackTheme.acidCyan.opacity(0.22), location: 0.35),
                    .init(color: QuackTheme.acidMagenta.opacity(0.18), location: 0.52),
                    .init(color: QuackTheme.warnYellow.opacity(0.15), location: 0.68),
                    .init(color: .clear, location: 0.88)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [tier.accentColor, QuackTheme.acidCyan, tier.accentColor], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 3
                )
                .padding(12)

            if isStory {
                VStack(spacing: 12) {
                    holoHeader

                    collectorPortraitBox
                        .frame(width: 224, height: 224)

                    VStack(spacing: 3) {
                        Text(duckName.uppercased())
                            .font(QuackTheme.condensedDisplay(size: 28))
                            .foregroundStyle(QuackTheme.creamText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)

                        Text("\(ratings.personality.uppercased()) · \(mood.title.uppercased())")
                            .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                            .foregroundStyle(mood.color)
                            .lineLimit(1)
                    }

                    holoStatsGrid
                    Spacer(minLength: 0)
                    holoFooter
                }
                .padding(26)
            } else {
                HStack(spacing: 20) {
                    VStack(spacing: 10) {
                        holoHeader
                        collectorPortraitBox
                            .frame(width: 196, height: 196)
                    }
                    .frame(width: 210)

                    VStack(alignment: .leading, spacing: 10) {
                        Text(duckName.uppercased())
                            .font(QuackTheme.condensedDisplay(size: 30))
                            .foregroundStyle(QuackTheme.creamText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)

                        Text("\(ratings.personality.uppercased()) · \(mood.title.uppercased())")
                            .font(QuackTheme.monoValue(size: 11, weight: .bold))
                            .foregroundStyle(mood.color)

                        holoStatsGrid

                        Spacer(minLength: 0)
                        holoFooter
                    }
                }
                .padding(26)
            }
        }
    }

    private var holoHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(ratings.overall)")
                    .font(QuackTheme.monoValue(size: 34, weight: .black))
                    .foregroundStyle(ratings.tier.accentColor)
                Text("\(ratings.position) · \(ratings.tier.displayLabel)")
                    .font(QuackTheme.monoValue(size: 10, weight: .bold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.8))
            }
            Spacer()
            Text(mood.stamp)
                .font(QuackTheme.condensedDisplay(size: 14))
                .foregroundStyle(mood.color)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(mood.color.opacity(0.15)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(mood.color, lineWidth: 1.5))
                .rotationEffect(.degrees(-6))
        }
    }

    private var collectorPortraitBox: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [QuackTheme.duckOrange.opacity(0.35), QuackTheme.acidCyan.opacity(0.16), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 120
                    )
                )

            Image("MicroduckCollectorArt")
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(ratings.tier.accentColor.opacity(0.65), lineWidth: 2)
                )
        }
    }

    private var holoStatsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
            ForEach(ratings.attributes) { attr in
                HStack(spacing: 4) {
                    Text(attr.code)
                        .font(QuackTheme.monoValue(size: 11, weight: .semibold))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.65))
                    Spacer()
                    Text("\(attr.value)")
                        .font(QuackTheme.monoValue(size: 14, weight: .bold))
                        .foregroundStyle(QuackTheme.acidCyan)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
            }
        }
    }

    private var holoFooter: some View {
        HStack(spacing: 6) {
            if let first = unlockedBadges.first {
                Text("\(first.glyph) \(first.name)")
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .foregroundStyle(first.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(first.color.opacity(0.15)))
                    .lineLimit(1)
            }
            if unlockedBadges.count > 1 {
                Text("+\(unlockedBadges.count - 1)")
                    .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                    .foregroundStyle(QuackTheme.acidCyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(QuackTheme.acidCyan.opacity(0.14)))
            }
            Spacer(minLength: 4)
            Text("QUACKDECK")
                .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                .foregroundStyle(QuackTheme.creamText.opacity(0.55))
        }
    }

    // 2. Thermal Receipt Skin (uses bespoke Monochrome Ink Line-Art Microduck)
    private var receiptCard: some View {
        let isStory = aspect == .story
        let ink = Color(hex: 0x16161d)
        let paper = Color(hex: 0xfaf8f2)

        return ZStack {
            Color(hex: 0x101018)

            VStack(spacing: 0) {
                serratedEdge(fill: paper, isTop: true).frame(height: 10)

                Group {
                    if isStory {
                        VStack(spacing: 12) {
                            receiptHeader(ink: ink)
                            Image("MicroduckInkStamp")
                                .resizable()
                                .scaledToFit()
                                .frame(height: 170)
                                .blendMode(.multiply)
                            receiptLedger(ink: ink)
                            Spacer(minLength: 0)
                            receiptFooter(ink: ink)
                        }
                    } else {
                        HStack(spacing: 18) {
                            VStack(spacing: 8) {
                                Image("MicroduckInkStamp")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 155, height: 155)
                                    .blendMode(.multiply)
                                Text(mood.stamp)
                                    .font(QuackTheme.condensedDisplay(size: 16))
                                    .foregroundStyle(Color(hex: 0xd94326))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 3)
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0xd94326), lineWidth: 2))
                                    .rotationEffect(.degrees(-5))
                            }
                            .frame(width: 175)

                            VStack(alignment: .leading, spacing: 8) {
                                receiptHeader(ink: ink)
                                receiptLedger(ink: ink)
                                Spacer(minLength: 0)
                                receiptFooter(ink: ink)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(paper)

                serratedEdge(fill: paper, isTop: false).frame(height: 10)
            }
            .padding(14)
        }
    }

    private func receiptHeader(ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("MICRODUCK CLINIC RECEIPT")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .foregroundStyle(ink)
                Spacer()
                Text("#\(book.life.boots)")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(ink.opacity(0.65))
            }
            Text("\(duckName.uppercased()) · \(robotId)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(ink.opacity(0.75))
            Rectangle().fill(ink.opacity(0.25)).frame(height: 1)
        }
    }

    private func receiptLedger(ink: Color) -> some View {
        let lines: [(String, String)] = [
            ("TIME AWAKE", ageText),
            ("DISTANCE WALKED", VetbookAnalytics.formatDistance(book.life.distance_m)),
            ("CUDDLES / FALLS", "\(book.life.pickups) / \(book.life.falls)"),
            ("SERVOS REPLACED", "\(VetbookAnalytics.totalServosReplaced(in: book))"),
            ("PEAK MOTOR", book.life.hottest_motor_c > 0 ? String(format: "%.1f °C", book.life.hottest_motor_c) : "—"),
            ("PACK LOW VOLTS", VetbookAnalytics.formatPackVoltage(book.life.lowest_volts)),
            ("BADGES EARNED", "\(unlockedBadges.count) / 27")
        ]
        return VStack(spacing: 4) {
            ForEach(lines, id: \.0) { row in
                HStack {
                    Text(row.0)
                    Spacer()
                    Text(row.1).fontWeight(.bold)
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(ink)
            }
        }
    }

    private func receiptFooter(ink: Color) -> some View {
        VStack(spacing: 6) {
            Rectangle().fill(ink.opacity(0.25)).frame(height: 1)
            HStack {
                Text("VERDICT: \(mood.title.uppercased())")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(ink)
                Spacer()
                Text("OVR \(ratings.overall)")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(ink)
            }
            Canvas { ctx, sz in
                var x: CGFloat = 0
                let widths: [CGFloat] = [2, 1, 3, 1, 2, 2, 1, 3, 2, 1, 1, 2, 3, 1, 2, 2]
                var idx = 0
                while x < sz.width {
                    let w = widths[idx % widths.count]
                    if idx % 2 == 0 {
                        ctx.fill(Path(CGRect(x: x, y: 0, width: w, height: sz.height)), with: .color(ink.opacity(0.85)))
                    }
                    x += w + 1.5
                    idx += 1
                }
            }
            .frame(height: 18)
        }
    }

    private func serratedEdge(fill: Color, isTop: Bool) -> some View {
        Canvas { ctx, size in
            var p = Path()
            let toothW: CGFloat = 12
            let count = Int(ceil(size.width / toothW))
            if isTop {
                p.move(to: CGPoint(x: 0, y: size.height))
                for i in 0...count {
                    p.addLine(to: CGPoint(x: CGFloat(i) * toothW + toothW * 0.5, y: 0))
                    p.addLine(to: CGPoint(x: CGFloat(i + 1) * toothW, y: size.height))
                }
            } else {
                p.move(to: CGPoint(x: 0, y: 0))
                for i in 0...count {
                    p.addLine(to: CGPoint(x: CGFloat(i) * toothW + toothW * 0.5, y: size.height))
                    p.addLine(to: CGPoint(x: CGFloat(i + 1) * toothW, y: 0))
                }
            }
            p.closeSubpath()
            ctx.fill(p, with: .color(fill))
        }
    }

    // 3. Game Boy Skin
    private var gameboyCard: some View {
        let isStory = aspect == .story
        let dark = Color(hex: 0x0f380f)
        let mid = Color(hex: 0x306230)
        let lcd = Color(hex: 0x9bbc0f)

        return ZStack {
            Color(hex: 0xc9c6b8)

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: 0x4b4e5a))
                .padding(16)

            Group {
                if isStory {
                    VStack(spacing: 14) {
                        gameboyTopBezel
                        ZStack {
                            lcd
                            VStack(spacing: 14) {
                                PixelDuckHeadView(moodKey: mood.key, paletteMode: .gameboyLcd, isAnimated: false, size: CGSize(width: 196, height: 140))
                                gameboyStatsBlock(dark: dark, mid: mid)
                                Spacer(minLength: 0)
                                Text(topFact.uppercased())
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(dark)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(16)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .padding(32)
                } else {
                    VStack(spacing: 8) {
                        gameboyTopBezel
                        ZStack {
                            lcd
                            HStack(spacing: 18) {
                                PixelDuckHeadView(moodKey: mood.key, paletteMode: .gameboyLcd, isAnimated: false, size: CGSize(width: 154, height: 110))
                                    .padding(8)
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(mid, lineWidth: 2))

                                gameboyStatsBlock(dark: dark, mid: mid)
                            }
                            .padding(14)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .padding(30)
                }
            }
        }
    }

    private var gameboyTopBezel: some View {
        HStack(spacing: 8) {
            Circle().fill(QuackTheme.dangerRed).frame(width: 8, height: 8)
            Text("BATTERY · DOT MATRIX VET-BOY")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.8))
            Spacer()
            Text("LV.\(ratings.overall)")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .foregroundStyle(Color(hex: 0x9bbc0f))
        }
    }

    private func gameboyStatsBlock(dark: Color, mid: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(duckName.uppercased())
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .foregroundStyle(dark)
                .lineLimit(1)

            Text("CLASS: \(ratings.position) · \(mood.stamp)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(mid)

            let staScore = ratings.value(forCode: "STA") ?? ratings.overall
            HStack(spacing: 6) {
                Text("STA")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(dark)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color(hex: 0x8bac0f))
                        Rectangle().fill(dark).frame(width: g.size.width * CGFloat(staScore) / 99.0)
                    }
                }
                .frame(height: 8)
            }

            HStack {
                Text("DIST \(VetbookAnalytics.formatDistance(book.life.distance_m))")
                Spacer()
                Text("BDG \(unlockedBadges.count)/27")
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(dark)

            Text("AWAKE \(ageText) · BOOTS \(book.life.boots)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(mid)
        }
    }

    // 4. Passport Skin (uses bespoke straight-on engraved MicroduckPassportPortrait)
    private var passportCard: some View {
        let isStory = aspect == .story
        let navy = Color(hex: 0x111a2e)
        let cream = Color(hex: 0xfaf8f2)
        let ink = Color(hex: 0x182032)

        return ZStack {
            cream

            VStack(spacing: 0) {
                HStack {
                    Text("PASSPORT · MICRODUCK REPUBLIC")
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                    Spacer()
                    Text("OVR \(ratings.overall)")
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .foregroundStyle(QuackTheme.warnYellow)
                }
                .foregroundStyle(cream)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(navy)

                Group {
                    if isStory {
                        VStack(spacing: 16) {
                            Image("MicroduckPassportPortrait")
                                .resizable()
                                .scaledToFill()
                                .frame(width: 196, height: 248)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ink.opacity(0.28), lineWidth: 1.5))
                            passportFields(ink: ink)
                            Spacer(minLength: 0)
                            passportMrz(ink: ink)
                        }
                    } else {
                        VStack(spacing: 12) {
                            HStack(spacing: 18) {
                                Image("MicroduckPassportPortrait")
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 128, height: 168)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ink.opacity(0.28), lineWidth: 1.5))

                                passportFields(ink: ink)
                            }
                            Spacer(minLength: 0)
                            passportMrz(ink: ink)
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    private func passportFields(ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("NAME / SERIAL")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(ink.opacity(0.55))
                    Text(duckName.uppercased())
                        .font(QuackTheme.condensedDisplay(size: 24))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer()
                Text(mood.stamp)
                    .font(QuackTheme.condensedDisplay(size: 13))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(mood.color.opacity(0.28)))
                    .overlay(Capsule().strokeBorder(ink.opacity(0.68), lineWidth: 1.5))
                    .rotationEffect(.degrees(-8))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                passportCell(label: "TRAIT", value: ratings.personality.uppercased(), ink: ink)
                passportCell(label: "STAR SIGN", value: (ratings.starSign ?? "UNSET").uppercased(), ink: ink)
                passportCell(label: "DISTANCE", value: VetbookAnalytics.formatDistance(book.life.distance_m), ink: ink)
                passportCell(label: "ISSUED", value: VetbookAnalytics.formatDate(book.opened).uppercased(), ink: ink)
            }
        }
    }

    private func passportCell(label: String, value: String, ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(ink.opacity(0.5))
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func passportMrz(ink: Color) -> some View {
        let code = duckName.uppercased().replacingOccurrences(of: " ", with: "<")
        return VStack(alignment: .leading, spacing: 2) {
            Text("P<DUCK<\(code)<<<<<<<<<<<<<<<<<<<<<<<<<<")
            Text("\(robotId.uppercased())<<\(ratings.tier.displayLabel)<OVR\(ratings.overall)<\(unlockedBadges.count)BDG<<<<<<<")
        }
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .foregroundStyle(ink.opacity(0.75))
        .lineLimit(1)
    }

    // 5. Polaroid Skin (uses bespoke candid workshop MicroduckPolaroidArt photo, bounded inside paper frame)
    private var polaroidCard: some View {
        let isStory = aspect == .story
        let frameCream = Color(hex: 0xfaf8f2)
        let ink = Color(hex: 0x16161d)

        return ZStack {
            Color(hex: 0x11111a)

            Group {
                if isStory {
                    // 360w - 36 outer - 36 inner = 288pt explicit square well
                    VStack(alignment: .leading, spacing: 14) {
                        ZStack(alignment: .topTrailing) {
                            Image("MicroduckPolaroidArt")
                                .resizable()
                                .scaledToFill()
                                .frame(width: 288, height: 288)
                                .clipped()

                            polaroidStickers
                                .padding(10)
                        }
                        .frame(width: 288, height: 288)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                        polaroidCaption(ink: ink)
                            .frame(width: 288, alignment: .leading)
                        Spacer(minLength: 0)
                    }
                    .padding(18)
                    .frame(width: 324, height: 604, alignment: .top)
                    .background(frameCream)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    HStack(spacing: 18) {
                        ZStack(alignment: .topTrailing) {
                            Image("MicroduckPolaroidArt")
                                .resizable()
                                .scaledToFill()
                                .frame(width: 245, height: 245)
                                .clipped()

                            polaroidStickers
                                .padding(10)
                        }
                        .frame(width: 245, height: 245)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                        VStack(alignment: .leading, spacing: 10) {
                            polaroidCaption(ink: ink)
                            Spacer(minLength: 0)
                            HStack {
                                Text("DISTANCE \(VetbookAnalytics.formatDistance(book.life.distance_m))")
                                Spacer()
                                Text("OVR \(ratings.overall)")
                            }
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(ink.opacity(0.68))
                        }
                    }
                    .padding(16)
                    .frame(width: 568, height: 283)
                    .background(frameCream)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var polaroidStickers: some View {
        HStack(spacing: 6) {
            Text("OVR \(ratings.overall)")
                .font(QuackTheme.monoValue(size: 11, weight: .black))
                .foregroundStyle(QuackTheme.inkBg)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(ratings.tier.accentColor))

            Text(mood.stamp)
                .font(QuackTheme.condensedDisplay(size: 12))
                .foregroundStyle(QuackTheme.inkBg)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(mood.color))
        }
    }

    private func polaroidCaption(ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(duckName)
                .font(QuackTheme.condensedDisplay(size: 26))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("\"\(topFact)\"")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ink.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            Text("\(ageText) awake · \(unlockedBadges.count) badges · \(mood.title)")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(ink.opacity(0.55))
        }
    }
}
