import SwiftUI
import UIKit

struct RootView: View {
    let appState: AppState

    @State private var selectedPortraitTab: PortraitTab = .live
    @State private var isLandscapeSensorsOpen: Bool = false
    @State private var currentIsLandscape: Bool = false
    @State private var didApplyLaunchArgs: Bool = false

    var body: some View {
        @Bindable var bindableState = appState

        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            Group {
                if isLandscape {
                    LandscapeShell(
                        appState: appState,
                        isSensorsDrawerOpen: $isLandscapeSensorsOpen
                    )
                } else {
                    PortraitShell(
                        appState: appState,
                        selectedTab: $selectedPortraitTab
                    )
                }
            }
            .onAppear {
                if !didApplyLaunchArgs {
                    didApplyLaunchArgs = true
                    let wantsLandscape = CommandLine.arguments.contains("--landscape")
                    if CommandLine.arguments.contains("--sensors") {
                        selectedPortraitTab = .sensors
                        isLandscapeSensorsOpen = true
                    }
                    if CommandLine.arguments.contains("--vetbook") {
                        selectedPortraitTab = .vetBook
                        if wantsLandscape || isLandscape {
                            appState.isLandscapeVetbookPresented = true
                        }
                    }
                    if wantsLandscape {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 150_000_000)
                            (UIApplication.shared.connectedScenes.first as? UIWindowScene)?
                                .requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeLeft))
                        }
                    }
                }
                currentIsLandscape = isLandscape
                syncVisibility(isLandscape: isLandscape)
            }
            .onChange(of: isLandscape) { _, newValue in
                appState.stopAllMotion()
                if newValue {
                    if selectedPortraitTab == .vetBook {
                        appState.isLandscapeVetbookPresented = true
                    }
                } else {
                    if appState.isLandscapeVetbookPresented {
                        selectedPortraitTab = .vetBook
                        appState.isLandscapeVetbookPresented = false
                    }
                }
                currentIsLandscape = newValue
                syncVisibility(isLandscape: newValue)
            }
            .onChange(of: selectedPortraitTab) { _, newTab in
                if newTab != .live {
                    appState.stopAllMotion()
                }
                syncVisibility(isLandscape: currentIsLandscape)
            }
            .onChange(of: appState.isDucksSheetPresented) { _, presented in
                if presented {
                    appState.stopAllMotion()
                }
            }
            .onChange(of: appState.isLandscapeVetbookPresented) { _, presented in
                if presented {
                    appState.stopAllMotion()
                }
                syncVisibility(isLandscape: currentIsLandscape)
            }
            .onChange(of: appState.pendingPortraitTabRequest) { _, requested in
                guard let requested else { return }
                appState.pendingPortraitTabRequest = nil
                if currentIsLandscape {
                    if requested == .vetBook {
                        appState.stopAllMotion()
                        appState.isLandscapeVetbookPresented = true
                    }
                } else {
                    if requested != .live {
                        appState.stopAllMotion()
                    }
                    selectedPortraitTab = requested
                }
            }
            .onChange(of: isLandscapeSensorsOpen) { _, _ in
                syncVisibility(isLandscape: currentIsLandscape)
            }
            .onChange(of: appState.isConnected) { _, connected in
                if connected {
                    syncVisibility(isLandscape: currentIsLandscape)
                }
            }
        }
        .background(QuackTheme.inkBg.ignoresSafeArea())
        .sheet(isPresented: $bindableState.isDucksSheetPresented) {
            DucksSheetView(appState: appState)
        }
        .sheet(
            isPresented: $bindableState.isLandscapeVetbookPresented,
            onDismiss: {
                if appState.pendingOpenDucksAfterVetbookDismiss {
                    appState.pendingOpenDucksAfterVetbookDismiss = false
                    appState.isDucksSheetPresented = true
                }
            }
        ) {
            VetBookView(appState: appState, isSheet: true)
        }
        .alert(
            "Robot Notice",
            isPresented: Binding(
                get: { appState.activeAlertMessage != nil },
                set: { if !$0 { appState.activeAlertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                appState.activeAlertMessage = nil
            }
        } message: {
            Text(appState.activeAlertMessage ?? "")
        }
    }

    private func syncVisibility(isLandscape: Bool) {
        let sensorsVisible = isLandscape ? isLandscapeSensorsOpen : (selectedPortraitTab == .sensors)
        appState.setSensorsVisible(sensorsVisible)
        let vetbookVisible = isLandscape ? appState.isLandscapeVetbookPresented : (selectedPortraitTab == .vetBook)
        appState.setVetbookVisible(vetbookVisible)
    }
}
