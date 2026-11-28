import SwiftUI

enum PortraitTab: Hashable {
    case live
    case sensors
    case vetBook
}

struct PortraitShell: View {
    let appState: AppState
    @Binding var selectedTab: PortraitTab

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            QuackTheme.inkBg
                .ignoresSafeArea()

            Group {
                switch selectedTab {
                case .live:
                    PortraitLiveView(
                        appState: appState,
                        onOpenSensorsTab: {
                            selectedTab = .sensors
                        }
                    )

                case .sensors:
                    SensorsDashboardView(
                        appState: appState,
                        isCompactDrawer: false,
                        canSelectJointForXRay: { jointName in
                            appState.canOpenJointInXRay(jointName: jointName)
                        },
                        onSelectJointForXRay: { jointName in
                            QuackHaptics.light()
                            appState.openJointInXRay(jointName: jointName, isLandscape: false)
                        }
                    )

                case .vetBook:
                    VetBookView(appState: appState, isSheet: false)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            floatingTabBar
        }
        .onAppear {
            appState.reconcileCockpitState()
        }
        .onChange(of: selectedTab) { _, _ in
            appState.reconcileCockpitState()
        }
    }

    private var floatingTabBar: some View {
        HStack(spacing: 8) {
            tabPill(
                title: "Live",
                systemImage: QuackIcon.live,
                isActive: !appState.isDucksSheetPresented && selectedTab == .live,
                showAlertDot: false
            ) {
                QuackHaptics.light()
                withAnimation(reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.85)) {
                    selectedTab = .live
                }
            }

            tabPill(
                title: "Sensors",
                systemImage: QuackIcon.sensors,
                isActive: !appState.isDucksSheetPresented && selectedTab == .sensors,
                showAlertDot: false
            ) {
                QuackHaptics.light()
                withAnimation(reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.85)) {
                    selectedTab = .sensors
                }
            }

            tabPill(
                title: "Vet Book",
                systemImage: QuackIcon.vetBook,
                isActive: !appState.isDucksSheetPresented && selectedTab == .vetBook,
                showAlertDot: appState.activeDuckHasHardwareTrips
            ) {
                QuackHaptics.light()
                withAnimation(reduceMotion ? .none : .spring(response: 0.28, dampingFraction: 0.85)) {
                    selectedTab = .vetBook
                }
            }

            tabPill(
                title: "Ducks",
                systemImage: QuackIcon.ducks,
                isActive: appState.isDucksSheetPresented,
                showAlertDot: false
            ) {
                QuackHaptics.light()
                appState.isDucksSheetPresented = true
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(height: 60)
        .quackGlassPill(cornerRadius: 30)
        .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func tabPill(
        title: String,
        systemImage: String,
        isActive: Bool,
        showAlertDot: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if isActive {
                    HStack(spacing: 7) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: systemImage)
                                .font(.system(size: 15, weight: .semibold))
                            if showAlertDot {
                                alertDot(borderColor: QuackTheme.duckOrange)
                            }
                        }
                        Text(title)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(QuackTheme.inkSurface)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(QuackTheme.duckOrange))
                    .contentShape(Capsule())
                } else {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: systemImage)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(QuackTheme.creamText.opacity(0.8))
                        if showAlertDot {
                            alertDot(borderColor: QuackTheme.inkSurface)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.white.opacity(0.06)))
                    .contentShape(Circle())
                }
            }
        }
        .buttonStyle(.quackTouch)
        .accessibilityLabel(showAlertDot ? "\(title), servo alert" : title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func alertDot(borderColor: Color) -> some View {
        Circle()
            .fill(QuackTheme.dangerRed)
            .frame(width: 8, height: 8)
            .overlay(Circle().strokeBorder(borderColor, lineWidth: 1.5))
            .offset(x: 4, y: -3)
    }
}
