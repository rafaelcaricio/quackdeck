import SwiftUI
import UIKit

enum TurnRockerStyle {
    case portraitSplit
    case landscapePill
    case landscapeCompact
}

struct TurnRockerView: View {
    let appState: AppState
    var style: TurnRockerStyle = .portraitSplit

    var body: some View {
        DriveAxisRockerView(
            appState: appState,
            style: style,
            leftTitle: style == .landscapeCompact ? "L" : "Turn L",
            rightTitle: style == .landscapeCompact ? "R" : "Turn R",
            leftSymbol: QuackIcon.turnLeft,
            rightSymbol: QuackIcon.turnRight,
            activeColor: QuackTheme.duckOrange,
            idleBorderColor: QuackTheme.creamText.opacity(0.12),
            pillBorderColor: QuackTheme.subtleBorder,
            accessibilityLeftLabel: "Turn left",
            accessibilityRightLabel: "Turn right",
            accessibilityHintText: "Hold to turn continuously in place, or activate for a short turn pulse",
            observedValue: appState.turnYawLeft,
            onApply: { yawLeft in
                appState.updateTurnRocker(yawLeft: yawLeft)
            }
        )
    }
}

struct StrafeRockerView: View {
    let appState: AppState
    var style: TurnRockerStyle = .portraitSplit

    var body: some View {
        DriveAxisRockerView(
            appState: appState,
            style: style,
            leftTitle: style == .landscapeCompact ? "L" : "Side L",
            rightTitle: style == .landscapeCompact ? "R" : "Side R",
            leftSymbol: QuackIcon.sideLeft,
            rightSymbol: QuackIcon.sideRight,
            activeColor: QuackTheme.acidCyan,
            idleBorderColor: QuackTheme.acidCyan.opacity(0.28),
            pillBorderColor: QuackTheme.acidCyan.opacity(0.32),
            accessibilityLeftLabel: "Side-walk left",
            accessibilityRightLabel: "Side-walk right",
            accessibilityHintText: "Hold to side-walk continuously, or activate for a short side-step pulse",
            observedValue: appState.strafeLeft,
            onApply: { strafeLeft in
                appState.updateStrafeRocker(strafeLeft: strafeLeft)
            }
        )
    }
}

private struct DriveAxisRockerView: View {
    let appState: AppState
    let style: TurnRockerStyle
    let leftTitle: String
    let rightTitle: String
    let leftSymbol: String
    let rightSymbol: String
    let activeColor: Color
    let idleBorderColor: Color
    let pillBorderColor: Color
    let accessibilityLeftLabel: String
    let accessibilityRightLabel: String
    let accessibilityHintText: String
    let observedValue: Double
    let onApply: (Double) -> Void

    @State private var activeDirection: Int = 0 // 1 = left (+axis), -1 = right (-axis)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isInhibited: Bool {
        appState.isDrivingInputInhibited
    }

    var body: some View {
        Group {
            switch style {
            case .portraitSplit:
                HStack(spacing: 6) {
                    axisButton(title: leftTitle, direction: 1, pillMode: .none)
                        .overlay {
                            TurnHoldTouchOverlay(mode: .fixed(1), isEnabled: !isInhibited) { direction in
                                if direction == 0 {
                                    releaseDirection(1)
                                } else {
                                    applyDirection(direction)
                                }
                            }
                            .accessibilityHidden(true)
                        }
                    axisButton(title: rightTitle, direction: -1, pillMode: .none)
                        .overlay {
                            TurnHoldTouchOverlay(mode: .fixed(-1), isEnabled: !isInhibited) { direction in
                                if direction == 0 {
                                    releaseDirection(-1)
                                } else {
                                    applyDirection(direction)
                                }
                            }
                            .accessibilityHidden(true)
                        }
                }

            case .landscapePill:
                HStack(spacing: 4) {
                    axisButton(title: leftTitle, direction: 1, pillMode: .standard)
                    axisButton(title: rightTitle, direction: -1, pillMode: .standard)
                }
                .padding(3)
                .quackGlassPill(borderColor: pillBorderColor)
                .overlay {
                    TurnHoldTouchOverlay(mode: .splitHorizontal, isEnabled: !isInhibited) { direction in
                        applyDirection(direction)
                    }
                    .accessibilityHidden(true)
                }

            case .landscapeCompact:
                HStack(spacing: 4) {
                    axisButton(title: leftTitle, direction: 1, pillMode: .compact)
                    axisButton(title: rightTitle, direction: -1, pillMode: .compact)
                }
                .padding(3)
                .quackGlassPill(borderColor: pillBorderColor)
                .overlay {
                    TurnHoldTouchOverlay(mode: .splitHorizontal, isEnabled: !isInhibited) { direction in
                        applyDirection(direction)
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .opacity(isInhibited ? 0.45 : 1.0)
        .onChange(of: observedValue) { _, newValue in
            if newValue == 0 && activeDirection != 0 {
                activeDirection = 0
            }
        }
        .onChange(of: isInhibited) { _, inhibited in
            if inhibited && activeDirection != 0 {
                activeDirection = 0
            }
        }
        .onChange(of: appState.inputResetGeneration) { _, _ in
            activeDirection = 0
        }
        .onDisappear {
            if activeDirection != 0 || observedValue != 0 {
                activeDirection = 0
                onApply(0)
            }
        }
    }

    private enum PillMode {
        case none
        case standard
        case compact
    }

    private func applyDirection(_ newDirection: Int) {
        if newDirection == 0 || isInhibited {
            if activeDirection != 0 {
                activeDirection = 0
            }
            if observedValue != 0 {
                onApply(0)
            }
            return
        }
        guard activeDirection != newDirection else { return }
        activeDirection = newDirection
        QuackHaptics.light()
        onApply(Double(newDirection))
    }

    private func releaseDirection(_ direction: Int) {
        guard activeDirection == direction else { return }
        activeDirection = 0
        if observedValue != 0 {
            onApply(0)
        }
    }

    private func pulseAccessibleStep(_ direction: Int) {
        guard !isInhibited else { return }
        applyDirection(direction)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            releaseDirection(direction)
        }
    }

    private func axisButton(title: String, direction: Int, pillMode: PillMode) -> some View {
        let isActive = activeDirection == direction
        let isLeft = direction > 0
        let symbolName = isLeft ? leftSymbol : rightSymbol
        let isPill = pillMode != .none

        return HStack(spacing: pillMode == .compact ? 3 : (isPill ? 4 : 5)) {
            if isLeft {
                Image(systemName: symbolName)
                    .font(.system(size: pillMode == .compact ? 11.5 : (isPill ? 12 : 13), weight: .semibold))
            }
            Text(title)
                .font(.system(size: pillMode == .compact ? 12 : (isPill ? 12.5 : 13.5), weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if !isLeft {
                Image(systemName: symbolName)
                    .font(.system(size: pillMode == .compact ? 11.5 : (isPill ? 12 : 13), weight: .semibold))
            }
        }
        .foregroundStyle(isActive ? QuackTheme.inkSurface : QuackTheme.creamText)
        .padding(.horizontal, pillMode == .compact ? 6 : (isPill ? 11 : 6))
        .frame(
            minWidth: pillMode == .compact ? 52 : (isPill ? 76 : nil),
            maxWidth: isPill ? nil : .infinity
        )
        .frame(height: isPill ? 38 : 46)
        .background {
            if isPill {
                Capsule()
                    .fill(isActive ? activeColor : Color.clear)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isActive ? activeColor : Color(hex: 0x161622))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isActive ? activeColor : idleBorderColor,
                                lineWidth: 1
                            )
                    )
            }
        }
        .scaleEffect(!reduceMotion && isActive ? 0.96 : 1.0)
        .animation(reduceMotion ? .none : .easeOut(duration: 0.1), value: isActive)
        .contentShape(
            isPill
                ? AnyShape(Capsule())
                : AnyShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLeft ? accessibilityLeftLabel : accessibilityRightLabel)
        .accessibilityHint(accessibilityHintText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            pulseAccessibleStep(direction)
        }
    }
}

private enum TurnTouchMode: Equatable {
    case fixed(Int)
    case splitHorizontal
}

private final class TurnTouchUIView: UIView {
    var onDetach: (() -> Void)?

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            onDetach?()
        }
    }
}

private struct TurnHoldTouchOverlay: UIViewRepresentable {
    let mode: TurnTouchMode
    var isEnabled: Bool = true
    let onDirectionChanged: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(mode: mode, isEnabled: isEnabled, onDirectionChanged: onDirectionChanged)
    }

    func makeUIView(context: Context) -> TurnTouchUIView {
        let view = TurnTouchUIView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isAccessibilityElement = false
        view.isUserInteractionEnabled = isEnabled
        view.onDetach = { [weak coordinator = context.coordinator] in
            coordinator?.resetIfNeeded(async: true)
        }

        let recognizer = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePress(_:))
        )
        recognizer.minimumPressDuration = 0
        recognizer.allowableMovement = 10_000
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        view.addGestureRecognizer(recognizer)
        context.coordinator.attachedView = view
        return view
    }

    func updateUIView(_ uiView: TurnTouchUIView, context: Context) {
        context.coordinator.mode = mode
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onDirectionChanged = onDirectionChanged
        uiView.isUserInteractionEnabled = isEnabled
        if !isEnabled {
            context.coordinator.resetIfNeeded(async: true)
        }
    }

    static func dismantleUIView(_ uiView: TurnTouchUIView, coordinator: Coordinator) {
        uiView.onDetach = nil
        coordinator.resetIfNeeded(async: true)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var mode: TurnTouchMode
        var isEnabled: Bool
        var onDirectionChanged: (Int) -> Void
        weak var attachedView: UIView?
        private var lastDirection: Int = 0

        init(mode: TurnTouchMode, isEnabled: Bool, onDirectionChanged: @escaping (Int) -> Void) {
            self.mode = mode
            self.isEnabled = isEnabled
            self.onDirectionChanged = onDirectionChanged
        }

        @objc func handlePress(_ recognizer: UILongPressGestureRecognizer) {
            guard isEnabled else {
                resetIfNeeded(async: false)
                return
            }
            switch recognizer.state {
            case .began, .changed:
                let direction: Int
                switch mode {
                case .fixed(let fixedDirection):
                    direction = fixedDirection
                case .splitHorizontal:
                    guard let view = attachedView ?? recognizer.view, view.bounds.width > 0 else {
                        return
                    }
                    let location = recognizer.location(in: view)
                    direction = location.x < view.bounds.midX ? 1 : -1
                }
                if lastDirection != direction {
                    lastDirection = direction
                    onDirectionChanged(direction)
                }

            case .ended, .cancelled, .failed:
                resetIfNeeded(async: false)

            default:
                break
            }
        }

        func resetIfNeeded(async: Bool) {
            guard lastDirection != 0 else { return }
            lastDirection = 0
            let callback = onDirectionChanged
            if async {
                DispatchQueue.main.async {
                    callback(0)
                }
            } else {
                callback(0)
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer.view !== gestureRecognizer.view
        }
    }
}
