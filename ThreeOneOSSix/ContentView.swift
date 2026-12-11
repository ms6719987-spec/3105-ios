import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.licenseActiveUsers) private var licenseActiveUsers
    private let footerHeight: CGFloat = 38
    @Environment(\.appLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var patchDraftCoordinator: PatchDraftCoordinator
    @EnvironmentObject private var patchStore: PatchProjectStore
    @EnvironmentObject private var repositoryStore: PackageRepositoryStore
    @State private var showSettings = false
    @State private var showLogs = false
    @State private var showAppGroupAlert = false
    @StateObject private var scanCoordinator = ScanCoordinator()
    @EnvironmentObject private var appState: AppState

    var body: some View {
        GeometryReader { viewport in
            ZStack(alignment: .bottom) {
                Group {
                    if horizontalSizeClass == .regular {
                        regularLayout
                    } else {
                        compactLayout
                    }
                }
                .frame(width: viewport.size.width,
                       height: max(0, viewport.size.height - footerHeight))
                .clipped()
                .frame(maxHeight: .infinity, alignment: .top)

                activeUsersFooter
                    .frame(width: viewport.size.width, height: footerHeight)
                    .background(Color.black)
                    .accessibilityIdentifier("fixedActiveUsersFooter")
                    .zIndex(1)
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .background(Color.black.ignoresSafeArea())
        }
        .tint(AppTheme.accent)
        .preferredColorScheme(.dark)
        .imageScale(.small)
        .onAppear {
#if !targetEnvironment(simulator)
            if SandboxAccess.needsWorseQuery, SandboxAccess.appGroup == nil {
                showAppGroupAlert = true
            }
#endif
        }
        .alert(language.text("appgroup.title"), isPresented: $showAppGroupAlert) {
            Button(language.text("common.ok")) {}
        } message: {
            Text(language.text("appgroup.message"))
        }
        .environmentObject(scanCoordinator)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showLogs) { LogView() }
        .sheet(isPresented: $scanCoordinator.isPresented) {
            ScanProgressSheet()
                .environmentObject(scanCoordinator)
                .environment(\.appLanguage, language)
        }
        .overlay(alignment: .bottom) {
            if scanCoordinator.isRunning && !scanCoordinator.isPresented {
                ScanRunningBanner()
                    .environmentObject(scanCoordinator)
                    .environment(\.appLanguage, language)
            }
        }
        .patchStorePresentation(patchStore)
        .repositoryStorePresentation(repositoryStore, patchStore: patchStore)
    }

    // Single-screen interface: all navigation tabs are removed.
    private var activeUsersFooter: some View {
        HStack(spacing: 7) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.red)
                .accessibilityHidden(true)
            Text("USUÁRIOS ATIVOS")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.78))
            Text(licenseActiveUsers)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.red)
        }
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .accessibilityElement(children: .combine)
    }

    private var compactLayout: some View {
        RoyalDashboardView()
    }

    private var regularLayout: some View {
        RoyalDashboardView()
    }


}
