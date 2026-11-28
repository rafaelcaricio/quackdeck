import SwiftUI

enum VetbookEventFilter: String, CaseIterable, Sendable, Equatable {
    case all = "All"
    case note = "Notes"
    case swap = "Swaps"
    case update = "Updates"
    case policy = "Policies"
    case charge = "Charges"

    func matches(_ kind: String) -> Bool {
        switch self {
        case .all: return true
        case .note: return kind == "note"
        case .swap: return kind == "swap"
        case .update: return kind == "update"
        case .policy: return kind == "policy"
        case .charge: return kind == "charge"
        }
    }
}

struct VetBookLogTabView: View {
    let appState: AppState
    let context: ActiveVetbookContext
    let book: Vetbook

    @State private var eventFilter: VetbookEventFilter = .all
    @State private var isSubmittingNote: Bool = false
    @State private var outcomeBanner: VetbookNoteOutcome?
    @FocusState private var isInputFocused: Bool

    private static let quickPresets: [String] = [
        "New feet",
        "Re-glued beak",
        "Servo check",
        "Tightened screws",
        "New battery"
    ]

    private var filteredEvents: [VetbookEvent] {
        // Preserve upstream chronological order, showing newest entries first without sorting by Pre-NTP dates.
        Array(book.events.reversed()).filter { eventFilter.matches($0.kind) }
    }

    var body: some View {
        let draftBinding = Binding<String>(
            get: { appState.vetbookNoteDraft(for: context.robotId) },
            set: { appState.setVetbookNoteDraft($0, for: context.robotId) }
        )

        VStack(spacing: 12) {
            noteComposerCard(draft: draftBinding)

            if let removed = appState.lastRemovedPendingNote,
               removed.robotId == context.robotId {
                undoRemovedNoteBanner(removed)
            }

            if !context.pendingNotes.isEmpty {
                pendingNotesCard
            }

            filterChips

            if filteredEvents.isEmpty {
                Text("No matching entries in this log yet.")
                    .font(.caption)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(18)
                    .quackInsetCard(cornerRadius: 16)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(Array(filteredEvents.enumerated()), id: \.offset) { _, event in
                        eventRow(event)
                    }
                }
            }

            Text("QuackDeck cannot remove a recorded entry from the robot (the robot keeps its newest 300 events). Only unsent queued notes can be removed.")
                .font(.caption2)
                .foregroundStyle(QuackTheme.creamText.opacity(0.52))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.top, 2)
        }
    }

    // MARK: - Composer

    private func noteComposerCard(draft: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("CLINIC & FIELD NOTE")
                    .font(QuackTheme.condensedDisplay(size: 14))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.85))
                Spacer()
                if !context.isLive && !context.isDemo {
                    Text("QUEUES OFFLINE")
                        .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                        .foregroundStyle(QuackTheme.warnYellow)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.quickPresets, id: \.self) { preset in
                        Button {
                            QuackHaptics.light()
                            if draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                draft.wrappedValue = preset
                            } else {
                                draft.wrappedValue += " · \(preset)"
                            }
                        } label: {
                            Text("+ \(preset)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(QuackTheme.acidCyan)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(QuackTheme.acidCyan.opacity(0.11))
                                        .overlay(Capsule().strokeBorder(QuackTheme.acidCyan.opacity(0.32), lineWidth: 1))
                                )
                        }
                        .buttonStyle(.quackTouch)
                        .disabled(isSubmittingNote)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Reglued beak, swapped horn, tightened screws...", text: draft)
                    .font(.subheadline)
                    .foregroundStyle(QuackTheme.creamText)
                    .focused($isInputFocused)
                    .submitLabel(.done)
                    .disabled(isSubmittingNote)
                    .onSubmit {
                        submitNote()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )

                Button {
                    submitNote()
                } label: {
                    HStack(spacing: 5) {
                        if isSubmittingNote {
                            ProgressView()
                                .controlSize(.small)
                                .tint(QuackTheme.inkSurface)
                        } else {
                            Text("STAMP")
                                .font(QuackTheme.condensedDisplay(size: 14))
                        }
                    }
                    .foregroundStyle(QuackTheme.inkSurface)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(QuackTheme.duckOrange))
                }
                .buttonStyle(.quackTouch)
                .disabled(isSubmittingNote || draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let outcomeBanner {
                HStack(spacing: 6) {
                    Image(systemName: outcomeBanner.isPositive ? QuackIcon.statusSuccess : QuackIcon.warning)
                        .font(.system(size: 12))
                    Text(outcomeBanner.message)
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(outcomeColor(for: outcomeBanner))
            }
        }
        .padding(14)
        .quackInsetCard(cornerRadius: 18)
    }

    // MARK: - Pending Offline Queue & Undo Banner

    private func undoRemovedNoteBanner(_ removed: RemovedPendingVetbookNote) -> some View {
        HStack(spacing: 10) {
            Text("Removed unsent note")
                .font(.caption.weight(.semibold))
                .foregroundStyle(QuackTheme.creamText)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                appState.undoRemovePendingVetbookNote()
            } label: {
                Text("UNDO")
                    .font(QuackTheme.monoValue(size: 11, weight: .bold))
                    .foregroundStyle(QuackTheme.inkSurface)
                    .padding(.horizontal, 12)
                    .frame(minHeight: QuackTheme.minTouchTarget - 8)
                    .background(Capsule().fill(QuackTheme.acidCyan))
                    .frame(minHeight: QuackTheme.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.quackTouch)

            Button {
                appState.dismissRemovedPendingNoteUndo()
            } label: {
                Image(systemName: QuackIcon.close)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(QuackTheme.creamText.opacity(0.65))
                    .frame(width: QuackTheme.minTouchTarget, height: QuackTheme.minTouchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.quackTouch)
            .accessibilityLabel("Dismiss undo notice")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .quackInsetCard(cornerRadius: 14, borderColor: QuackTheme.acidCyan.opacity(0.45))
    }

    private var pendingNotesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("UNSENT NOTES (\(context.pendingNotes.count))")
                    .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                    .foregroundStyle(QuackTheme.warnYellow)

                Spacer()

                if context.isLive, let robotId = context.robotId {
                    Button {
                        Task {
                            await appState.flushPendingVetbookNotes(for: robotId, force: true)
                        }
                    } label: {
                        Text(appState.isFlushingVetbookNotes ? "Syncing..." : "Sync Now")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(QuackTheme.inkSurface)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .background(Capsule().fill(QuackTheme.warnYellow))
                            .frame(minHeight: QuackTheme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.quackTouch)
                    .disabled(appState.isFlushingVetbookNotes)
                }
            }

            if let syncError = appState.pendingNotesSyncError {
                Text(syncError)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(QuackTheme.dangerRed)
            }

            ForEach(context.pendingNotes) { note in
                let isInFlight = appState.sendingPendingNoteId == note.id
                HStack(spacing: 8) {
                    Circle()
                        .fill(isInFlight ? QuackTheme.acidCyan : (note.deliveryUncertain ? QuackTheme.dangerRed : QuackTheme.warnYellow))
                        .frame(width: 6, height: 6)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.text)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(QuackTheme.creamText)
                        if isInFlight {
                            Text("Sending to robot…")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(QuackTheme.acidCyan)
                        } else if note.deliveryUncertain {
                            Text("Delivery unconfirmed · Check log before retrying or removing")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(QuackTheme.dangerRed)
                        } else {
                            Text("Queued \(VetbookAnalytics.formatShortDate(note.createdAt))")
                                .font(.caption2)
                                .foregroundStyle(QuackTheme.creamText.opacity(0.58))
                        }
                    }

                    Spacer()

                    if isInFlight {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(QuackTheme.acidCyan)
                            Text("SENDING")
                                .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                                .foregroundStyle(QuackTheme.acidCyan)
                        }
                        .padding(.horizontal, 8)
                    } else {
                        if note.deliveryUncertain, context.isLive, let robotId = context.robotId {
                            Button {
                                Task {
                                    await appState.flushPendingVetbookNotes(for: robotId, force: true, onlyNoteId: note.id)
                                }
                            } label: {
                                Text("Retry")
                                    .font(QuackTheme.monoValue(size: 10.5, weight: .bold))
                                    .foregroundStyle(QuackTheme.inkSurface)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 34)
                                    .background(Capsule().fill(QuackTheme.warnYellow))
                                    .frame(minHeight: QuackTheme.minTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.quackTouch)
                            .disabled(appState.isFlushingVetbookNotes)
                        }

                        if let robotId = context.robotId {
                            Button {
                                appState.removePendingVetbookNote(robotId: robotId, noteId: note.id)
                            } label: {
                                Image(systemName: QuackIcon.delete)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(QuackTheme.creamText.opacity(0.72))
                                    .frame(width: QuackTheme.minTouchTarget, height: QuackTheme.minTouchTarget)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.quackTouch)
                            .accessibilityLabel("Remove unsent note")
                        }
                    }
                }
            }
        }
        .padding(12)
        .quackInsetCard(cornerRadius: 16, borderColor: QuackTheme.warnYellow.opacity(0.45))
    }

    // MARK: - Category Filters & Timeline Feed

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VetbookEventFilter.allCases, id: \.self) { filter in
                    let isSelected = eventFilter == filter
                    Button {
                        QuackHaptics.light()
                        eventFilter = filter
                    } label: {
                        Text(filter.rawValue)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isSelected ? QuackTheme.inkSurface : QuackTheme.creamText.opacity(0.75))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(isSelected ? QuackTheme.acidCyan : QuackTheme.inkCard))
                            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : QuackTheme.subtleBorder, lineWidth: 1))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.quackTouch)
                }
            }
        }
    }

    private func eventRow(_ event: VetbookEvent) -> some View {
        let style = styleForKind(event.kind)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: style.icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(style.color)
                .frame(width: 30, height: 30)
                .background(Circle().fill(style.color.opacity(0.15)))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(event.kind.uppercased())
                        .font(QuackTheme.monoValue(size: 9.5, weight: .bold))
                        .foregroundStyle(style.color)
                    Spacer()
                    Text(VetbookAnalytics.formatDate(event.at))
                        .font(QuackTheme.monoValue(size: 10, weight: .medium))
                        .foregroundStyle(QuackTheme.creamText.opacity(0.5))
                }
                Text(event.text)
                    .font(.subheadline)
                    .foregroundStyle(QuackTheme.creamText.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .quackInsetCard(cornerRadius: 15)
    }

    private func styleForKind(_ kind: String) -> (icon: String, color: Color) {
        switch kind {
        case "swap": return ("arrow.triangle.swap", QuackTheme.acidMagenta)
        case "note": return (QuackIcon.note, QuackTheme.duckOrange)
        case "update": return ("arrow.down.circle", QuackTheme.acidCyan)
        case "policy": return ("cpu", QuackTheme.okGreen)
        case "charge": return ("battery.100", QuackTheme.warnYellow)
        case "opened": return ("book.closed", QuackTheme.creamText)
        default: return ("circle.fill", QuackTheme.creamText.opacity(0.6))
        }
    }

    private func outcomeColor(for outcome: VetbookNoteOutcome) -> Color {
        switch outcome {
        case .sent: return QuackTheme.okGreen
        case .queuedOffline, .uncertain: return QuackTheme.warnYellow
        case .refused, .failed: return QuackTheme.dangerRed
        }
    }

    private func submitNote() {
        let submittedRobotId = context.robotId
        let raw = appState.vetbookNoteDraft(for: submittedRobotId)
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmittingNote else { return }

        isSubmittingNote = true
        isInputFocused = false
        Task {
            let outcome = await appState.addVetbookNote(trimmed, forRobotId: submittedRobotId)
            isSubmittingNote = false
            outcomeBanner = outcome
            if outcome.shouldClearDraft {
                appState.clearVetbookNoteDraftIfUnchanged(raw, for: submittedRobotId)
            }
            if outcome.isPositive {
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                outcomeBanner = nil
            }
        }
    }
}
