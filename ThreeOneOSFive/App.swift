import SwiftUI
import UIKit

@main
struct ThreeOneOSFiveApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var patchDraftCoordinator = PatchDraftCoordinator()
    @StateObject private var fileOperationCoordinator = FileOperationCoordinator()
    @StateObject private var repositoryStore = PackageRepositoryStore()
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @State private var showAttribution = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        setupLogCapture()
        log("app: 3105 launching — iOS \(AppInfo.osVersion) (\(AppInfo.osBuild)) \(AppInfo.machineName)")
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: languageCode) ?? .english
    }

    var body: some Scene {
        WindowGroup {
            LicenseGate {
            AuthorizedLibraryView {
            ContentView()
                .environmentObject(appState)
                .environmentObject(patchDraftCoordinator)
                .environmentObject(fileOperationCoordinator)
                .environmentObject(repositoryStore)
                .environment(\.appLanguage, language)
                .environment(\.locale, language.locale)
            .displayIdentityAttribution(isPresented: $showAttribution, enabled: true)
            .sheet(isPresented: $showAttribution) {
                DisplayAttributionSheet()
            }
            .onAppear {
                appState.detectSupport()
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                appState.detectSupport()
            }
            .onOpenURL { url in
                patchDraftCoordinator.presentImport(url)
            }
            }
            }
        }
    }
}

private struct AuthorizedLibraryView<Content: View>: View {
    @StateObject private var patchStore = PatchProjectStore()
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        content().environmentObject(patchStore)
    }
}

class AppState: ObservableObject {
    @Published var exploitStatus: ExploitStatus = .notStarted
    @Published var unsupportedMessage: String?
    @Published var kernelExploitRunning = false

    private var autoRunAttempted = false

    var kernelExploitApplicable: Bool {
        KernelExploit.isApplicable(
            major: AppInfo.versionTuple.major,
            minor: AppInfo.versionTuple.minor,
            patch: AppInfo.versionTuple.patch,
            build: AppInfo.osBuild
        )
    }

    var isSupported: Bool { unsupportedMessage == nil }

    func detectSupport() {
        let v = AppInfo.versionTuple
        let supported = ExploitSupportPolicy.isSupported(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        )
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--simulate-access") {
            exploitStatus = .success(method: "Simulator preview")
        }
#endif

        unsupportedMessage = supported ? nil : "iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))"
        if let unsupportedMessage {
            exploitStatus = .unsupported(unsupportedMessage)
            return
        }

        let applicable = KernelExploit.isApplicable(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        )
        guard applicable else { return }

        refreshKernelExploitStatus()
        maybeAutoRunKernelExploit()
    }

    private func maybeAutoRunKernelExploit() {
        guard !kernelExploitRunning,
              !exploitStatus.isSuccess,
              !exploitStatus.isFailed,
              !autoRunAttempted else { return }
        autoRunAttempted = true
        log("app: starting kernel exploit automatically")
        runKernelExploitIfNeeded()
    }

    private func refreshKernelExploitStatus() {
        guard !kernelExploitRunning else { return }

        // iOS < 26: kernel R/W success persists (no sandbox probe)
        // iOS >= 26: verify full sandbox escape is still active
        if KernelExploit.requiresSandboxEscape {
            if KernelExploit.hasSandboxAccess() {
                if !exploitStatus.isSuccess {
                    exploitStatus = .success(method: "kexploit")
                    log("app: existing sandbox access is still active; skipping kernel exploit")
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
        log("app: running kernel exploit on background...")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = KernelExploit.run()
            DispatchQueue.main.async {
                self.kernelExploitRunning = false
                if ok {
                    self.exploitStatus = .success(method: "kexploit")
                    if KernelExploit.requiresSandboxEscape {
                        log("app: kernel exploit success — sandbox access verified")
                    } else {
                        log("app: kernel exploit success — kernel access active")
                    }
                } else {
                    self.exploitStatus = .failed(method: "kexploit", code: -1)
                    log("app: kernel exploit failed — relaunch the app before retrying")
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
                        LinearGradient(colors: [Color(red: 0.035, green: 0.015, blue: 0.065), Color(red: 0.12, green: 0.025, blue: 0.23), .black], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
                        ScrollView {
                            VStack(spacing: 0) {
                                Spacer(minLength: 24)
                                VStack(spacing: 25) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 44, weight: .bold))
                                        .foregroundColor(.white)
                                        .shadow(color: .purple.opacity(0.65), radius: 16)
                                    Text("EXTERNAL")
                                        .font(.system(size: 32, weight: .black, design: .rounded))
                                        .tracking(4).foregroundColor(Color(red: 0.73, green: 0.32, blue: 1))
                                    Text("ENTRAR NA SUA CONTA")
                                        .font(.system(size: 12, weight: .semibold))
                                        .tracking(2.5).foregroundColor(.white.opacity(0.7))
                                    VStack(spacing: 14) {
                                        HStack(spacing: 14) {
                                            Image(systemName: "lock.fill").foregroundColor(Color(red: 0.73, green: 0.35, blue: 1))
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
                                                .background(LinearGradient(colors: [Color(red: 0.65, green: 0.12, blue: 1), Color(red: 0.36, green: 0.025, blue: 0.68)], startPoint: .leading, endPoint: .trailing))
                                                .clipShape(RoundedRectangle(cornerRadius: 15))
                                                .shadow(color: .purple.opacity(0.25), radius: 12)
                                        }.disabled(busy || login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                        if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
                                    }.padding(20)
                                        .background(Color.black.opacity(0.35))
                                        .clipShape(RoundedRectangle(cornerRadius: 22))
                                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.purple.opacity(0.25), lineWidth: 1))
                                }.frame(maxWidth: 420)
                                Spacer(minLength: 32)
                                Text("© Teus ios").font(.system(size: 12, weight: .medium)).foregroundColor(Color(red: 0.73, green: 0.35, blue: 1))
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
