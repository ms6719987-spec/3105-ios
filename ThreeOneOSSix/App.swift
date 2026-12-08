import SwiftUI
import UIKit

@main
struct ThreeOneOSSixApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var patchDraftCoordinator = PatchDraftCoordinator()
    @StateObject private var fileOperationCoordinator = FileOperationCoordinator()
    @StateObject private var patchStore = PatchProjectStore()
    @StateObject private var repositoryStore = PackageRepositoryStore()
    @StateObject private var migrationTaskCenter = MigrationTaskCenter()
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @State private var showOnboarding = false
    @State private var showAttribution = false
    @State private var updateOffer: AppUpdateChecker.Offer?
    @State private var configImportError: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        // Seed the UI language before the first view body runs. `@AppStorage`
        // reads UserDefaults on every access, so a write here is visible to
        // the first render. A stored value always wins — see seedIfNeeded.
        LanguageResolver.seedIfNeeded()
        setupLogCapture()
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let appBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let cpu = DeviceCPU.cpuFamily.map { String(format: "0x%X", $0) } ?? "unknown"
        log("app: 3106 \(appVersion) (\(appBuild)) launching — iOS \(AppInfo.osVersion) (\(AppInfo.osBuild)) \(AppInfo.machineName) cpu=\(cpu)")
        SandboxAccess.prepare()
        TempSpaceRegistry.purgeExpired()
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: languageCode) ?? .english
    }

    private func importConfigPackage(at url: URL) {
        do {
            _ = try MigrationConfigBackupService.importPackage(at: url)
            migrationTaskCenter.refreshStoredSets()
            configImportError = nil
            log("migration: config package imported — \(url.lastPathComponent)")
        } catch {
            log("migration: config package import failed — \(error)")
            configImportError = language.errorText(error)
        }
    }

    /// GestaltX #133: a share extension may drop packages into the App Group
    /// inbox without delivering an onOpenURL callback. Read whichever App
    /// Group the side-loaded build was actually signed with.
    private func importSharedConfigPackages() {
        guard let group = SandboxAccess.appGroup,
              let inbox = FileManager.default
                .containerURL(forSecurityApplicationGroupIdentifier: group)?
                .appendingPathComponent("SharedConfigInbox", isDirectory: true) else { return }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: inbox,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        for url in urls where url.pathExtension.lowercased()
            == MigrationConfigBackupService.packageExtension {
            importConfigPackage(at: url)
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func checkForUpdate() {
        Task {
            guard let offer = await AppUpdateChecker.check() else { return }
            await MainActor.run { updateOffer = offer }
        }
    }

    /// Foreground-switch variant: 30-minute throttle lives in the checker
    /// (persisted), so repeated quick app switches cost nothing.
    private func checkForUpdateThrottled() {
        Task {
            guard let offer = await AppUpdateChecker.throttledForegroundCheck() else { return }
            await MainActor.run { updateOffer = offer }
        }
    }

    var body: some Scene {
        WindowGroup {
            LicenseGate {
            ZStack {
                ContentView()
                    .environmentObject(appState)
                    .environmentObject(patchDraftCoordinator)
                    .environmentObject(fileOperationCoordinator)
                    .environmentObject(patchStore)
                    .environmentObject(repositoryStore)
                    .environmentObject(migrationTaskCenter)
                    .environment(\.appLanguage, language)
                    .environment(\.locale, language.locale)
                    .opacity(showOnboarding ? 0 : 1)
                    .allowsHitTesting(!showOnboarding)

                if showOnboarding {
                    OnboardingView {
                        OnboardingStore.markCompleted()
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                            showOnboarding = false
                        }
                        appState.detectSupport()
                        // Automatic update prompt disabled.
                    }
                    .environment(\.appLanguage, language)
                    .environment(\.locale, language.locale)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.98))
                    )
                    .zIndex(1)
                }
            }
            .displayIdentityAttribution(isPresented: $showAttribution, enabled: !showOnboarding)
            .sheet(isPresented: $showAttribution) {
                DisplayAttributionSheet()
            }
            .alert(
                language.text("config.import_error.title"),
                isPresented: .init(
                    get: { configImportError != nil },
                    set: { if !$0 { configImportError = nil } }
                )
            ) {
                Button(language.text("common.ok"), role: .cancel) {
                    configImportError = nil
                }
            } message: {
                Text(configImportError ?? "")
            }
            .alert(item: $updateOffer) { offer in
                Alert(
                    title: Text(language.text("update.title")),
                    message: Text(language.text("update.message", offer.version) + "\n" + language.text("update.current", AppInfo.appVersion)),
                    primaryButton: .default(Text(language.text("update.agree"))) {
                        UIApplication.shared.open(offer.url)
                    },
                    secondaryButton: .cancel(Text(language.text("common.cancel"))) {}
                )
            }
            .onAppear {
                if !showOnboarding {
                    appState.detectSupport()
                    // Automatic update prompt disabled.
                }
                migrationTaskCenter.refreshPendingResumes()
                importSharedConfigPackages()
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active, !showOnboarding else { return }
                appState.detectSupport()
                // 3.2.4: also probe for updates on foreground switches —
                // the cold-start check alone misses releases published
                // while the app idles in the background. Throttled to one
                // probe per 30 minutes; failures stay silent here.
                // Automatic update prompt disabled.
            }
            .onOpenURL { url in
                // Config backup packages (.3106cfg) route to the migration
                // importer; everything else stays on the patch-package path.
                if url.isFileURL,
                   url.pathExtension.lowercased() == MigrationConfigBackupService.packageExtension {
                    importConfigPackage(at: url)
                    return
                }
                patchDraftCoordinator.presentImport(url)
            }
            }
        }
    }
}

class AppState: ObservableObject {
    @Published var exploitStatus: ExploitStatus = .notStarted
    @Published var unsupportedMessage: String?

    /// Same storage key as the `@AppStorage` in `ThreeOneOSSixApp`. AppState
    /// is a plain class, so it cannot read the struct's property directly —
    /// it resolves the language from the shared defaults instead.
    private var language: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: AppLanguage.storageKey) ?? "")
            ?? .english
    }
    @Published var kernelExploitRunning = false

    var kernelExploitApplicable: Bool {
        KernelExploit.isApplicable(
            major: AppInfo.versionTuple.major,
            minor: AppInfo.versionTuple.minor,
            patch: AppInfo.versionTuple.patch,
            build: AppInfo.osBuild,
            isA10: DeviceCPU.isA10
        )
    }

    var isSupported: Bool { unsupportedMessage == nil }

    func detectSupport() {
        let v = AppInfo.versionTuple
        let supported = ExploitSupportPolicy.isSupported(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild,
            isA10: DeviceCPU.isA10
        )
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--simulate-access") {
            exploitStatus = .success(method: "Simulator preview")
        }
#endif

        if !supported {
            // The explanation lives in RejectionReason so onboarding can show
            // the identical copy without a second hand-maintained copy drifting
            // the moment a version boundary moves.
            if let reason = RejectionReason.make(
                major: v.major,
                minor: v.minor,
                patch: v.patch,
                build: AppInfo.osBuild,
                osVersion: "iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))",
                isA10: DeviceCPU.isA10
            ) {
                unsupportedMessage = language.text(reason.key, reason.arguments)
            }
        }
        if let unsupportedMessage {
            exploitStatus = .unsupported(unsupportedMessage)
            return
        }

        let applicable = KernelExploit.isApplicable(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild,
            isA10: DeviceCPU.isA10
        )
        guard applicable else { return }

        refreshKernelExploitStatus()
        // Deliberately no auto-run. The kernel chain reboots the device when it
        // goes wrong, and a process that quietly executes an exploit at launch
        // gives the user no chance to consent or to read what happened. The
        // Unlock screen is the only entry point now; `kernelExploitRunning`,
        // `exploitStatus` and the banner state drive it.
    }

    /// True when the app should offer the Unlock screen: a kernel backend that
    /// has not succeeded yet. Deliberately excludes a settled failure — retrying
    /// automatically after a failure would recreate the silent loop this change
    /// removed. The user re-opens Unlock explicitly to try again.
    var needsUnlock: Bool {
        ExploitSupportPolicy.requiresExplicitUnlock(
            isKernelBackend: SandboxAccess.backend == .kernel,
            hasAccess: exploitStatus.isSuccess
        )
    }

    private func refreshKernelExploitStatus() {
        guard !kernelExploitRunning else { return }

        // iOS < 26: kernel R/W success persists (no sandbox probe)
        // iOS >= 26: verify full sandbox escape is still active
        if KernelExploit.requiresSandboxEscape {
            if KernelExploit.hasSandboxAccess() {
                if !exploitStatus.isSuccess {
                    exploitStatus = .success(method: SandboxAccess.backend.displayName)
                    log("app: existing \(SandboxAccess.backend.displayName) access is still active")
                }
            } else if exploitStatus.isSuccess {
                exploitStatus = .notStarted
                log("app: sandbox access is no longer active")
            }
        }
    }

    func runKernelExploitIfNeeded() {
        refreshKernelExploitStatus()
        guard !kernelExploitRunning,
              !exploitStatus.isSuccess,
              !exploitStatus.isFailed else { return }
        kernelExploitRunning = true
        exploitStatus = .notStarted
        let backend = SandboxAccess.backend
        log("app: running \(backend.displayName) access setup on background...")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = KernelExploit.run()
            DispatchQueue.main.async {
                self.kernelExploitRunning = false
                if ok {
                    self.exploitStatus = .success(method: backend.displayName)
                    if backend == .kernel {
                        log("app: kernel access active")
                    } else {
                        log("app: \(backend.displayName) access active")
                    }
                } else {
                    self.exploitStatus = .failed(method: backend.displayName, code: -1)
                    if backend == .worseQuery && !SandboxAccess.hasAppGroup {
                        log("app: worse_query needs an App Group; re-sign with a tool that provides one")
                    } else {
                        log("app: \(backend.displayName) setup failed — relaunch the app before retrying")
                    }
                }
            }
        }
    }
}

struct LicenseExpiryKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    var licenseExpiry: Date? {
        get { self[LicenseExpiryKey.self] }
        set { self[LicenseExpiryKey.self] = newValue }
    }
}

private struct LicenseGate<Content: View>: View {
    @AppStorage("license.savedLogin") private var savedLogin = ""
    @Environment(\.scenePhase) private var phase
    @State private var login = ""
    @State private var authorized = false
    @State private var expiryDate: Date?
    @State private var busy = false
    @State private var message = ""
    private let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    private struct LicenseResponse: Decodable {
        let allowed: Bool
        let message: String
        let validade: String?
    }

    var body: some View {
        Group {
            if authorized {
                content().environment(\.licenseExpiry, expiryDate)
            } else {
                GeometryReader { geometry in
                    ZStack {
                        Color.black.ignoresSafeArea()
                        LinearGradient(colors: [Color(red: 0.045, green: 0.025, blue: 0.03), Color(red: 0.14, green: 0.035, blue: 0.025), .black], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
                        ScrollView {
                            VStack(spacing: 0) {
                                Spacer(minLength: 24)
                                VStack(spacing: 25) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 44, weight: .bold))
                                        .foregroundColor(.white)
                                        .shadow(color: .red.opacity(0.65), radius: 16)
                                    Text("EXTERNAL")
                                        .font(.system(size: 32, weight: .black, design: .rounded))
                                        .tracking(4).foregroundColor(Color(red: 1, green: 0.15, blue: 0.2))
                                    Text("ENTRAR NA SUA CONTA")
                                        .font(.system(size: 12, weight: .semibold))
                                        .tracking(2.5).foregroundColor(.white.opacity(0.7))
                                    VStack(spacing: 14) {
                                        HStack(spacing: 14) {
                                            Image(systemName: "lock.fill").foregroundColor(Color(red: 1, green: 0.25, blue: 0.28))
                                            TextField("Key", text: $login)
                                                .textInputAutocapitalization(.never).autocorrectionDisabled(true)
                                                .foregroundColor(.white).disabled(busy).onSubmit { submit() }
                                        }.padding(.horizontal, 16).frame(height: 48)
                                            .background(Color.white.opacity(0.065))
                                            .clipShape(RoundedRectangle(cornerRadius: 15))
                                            .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.12), lineWidth: 1))
                                        Button(action: submit) {
                                            HStack {
                                                if busy { ProgressView().tint(.white) }
                                                else { Text("ENTRAR").font(.system(size: 15, weight: .bold)).tracking(2) }
                                                Spacer()
                                                Image(systemName: "arrow.right").font(.system(size: 17, weight: .semibold))
                                            }.padding(.horizontal, 18).frame(height: 52).foregroundColor(.white)
                                                .background(LinearGradient(colors: [Color(red: 1, green: 0.22, blue: 0.27), Color(red: 0.63, green: 0.015, blue: 0.035)], startPoint: .leading, endPoint: .trailing))
                                                .clipShape(RoundedRectangle(cornerRadius: 15))
                                                .shadow(color: .red.opacity(0.25), radius: 12)
                                        }.disabled(busy || login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                        if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
                                    }.padding(20)
                                        .background(Color.black.opacity(0.35))
                                        .clipShape(RoundedRectangle(cornerRadius: 22))
                                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.red.opacity(0.25), lineWidth: 1))
                                }.frame(maxWidth: 420)
                                Spacer(minLength: 32)
                                Text("© Teus ios").font(.system(size: 12, weight: .medium)).foregroundColor(Color(red: 1, green: 0.28, blue: 0.3))
                                    .padding(.bottom, 20)
                            }.padding(.horizontal, 26).frame(maxWidth: .infinity)
                                .frame(minHeight: geometry.size.height)
                        }.scrollIndicators(.hidden)
                    }
                }.preferredColorScheme(.dark)
            }
        }
        .task {
            login = savedLogin
            if !savedLogin.isEmpty { await verify(savedLogin) }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { break }
                if phase == .active && authorized && !busy { await verify(savedLogin) }
            }
        }
        .task(id: expiryDate) {
            guard let deadline = expiryDate else { return }
            while !Task.isCancelled {
                if Date() >= deadline {
                    authorized = false
                    message = "Key expirada"
                    return
                }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
        .onChange(of: phase) { value in
            if value == .active && authorized && !busy {
                Task { await verify(savedLogin) }
            }
        }
    }

    private func submit() {
        let value = login.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !value.isEmpty else { return }
        Task { await verify(value) }
    }

    @MainActor private func verify(_ value: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            guard let deviceID = UIDevice.current.identifierForVendor?.uuidString else {
                authorized = false
                message = "Não foi possível identificar o dispositivo."
                return
            }
            var request = URLRequest(url: URL(string: "https://obivuyrvwlfaxmfmhuqx.supabase.co/functions/v1/smooth-function")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("sb_publishable_AC-kA9ebjSMQSe7GBGbCfA_-4zKuTDU", forHTTPHeaderField: "apikey")
            request.httpBody = try JSONEncoder().encode(["login": value, "device_id": deviceID])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let result = try JSONDecoder().decode(LicenseResponse.self, from: data)
            guard result.allowed else {
                authorized = false
                message = result.message
                return
            }
            expiryDate = nil
            if let expiry = result.validade {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(secondsFromGMT: 0)!
                let formatter = DateFormatter()
                formatter.calendar = calendar
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = calendar.timeZone
                formatter.dateFormat = "yyyy-MM-dd"
                if let date = formatter.date(from: expiry) {
                    expiryDate = calendar.date(byAdding: .day, value: 1, to: date)
                }
            }
            guard let deadline = expiryDate, deadline > Date() else {
                authorized = false
                message = "Validade ausente ou expirada"
                return
            }
            savedLogin = value
            message = ""
            authorized = true
        } catch {
            authorized = false
            message = "Não foi possível verificar o acesso. Tente novamente."
        }
    }
}
