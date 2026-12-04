import SwiftUI
import UIKit

@main
struct ThreeOneOSFiveApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var patchDraftCoordinator = PatchDraftCoordinator()
    @StateObject private var fileOperationCoordinator = FileOperationCoordinator()
    @StateObject private var patchStore = PatchProjectStore()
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
            ContentView()
                .environmentObject(appState)
                .environmentObject(patchDraftCoordinator)
                .environmentObject(fileOperationCoordinator)
                .environmentObject(patchStore)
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


private struct LicenseGate<Content: View>: View {
    @AppStorage("license.savedLogin") private var savedLogin = ""
    @Environment(\.scenePhase) private var phase
    @State private var login = ""
    @State private var authorized = false
    @State private var busy = false
    @State private var message = ""
    private let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    private struct Payload: Decodable {
        let usuarios: [License]
    }
    private struct License: Decodable {
        let login: String
        let ativo: Bool
        let validade: String
    }

    var body: some View {
        Group {
            if authorized {
                content()
            } else {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 22) {
                        Image(systemName: "lock.shield").font(.system(size: 48)).foregroundColor(.red)
                        Text("ACESSO").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundColor(.red)
                        TextField("Seu login", text: $login)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .padding(16)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.red.opacity(0.6)))
                            .disabled(busy)
                            .onSubmit { submit() }
                        Button(action: submit) {
                            Group {
                                if busy { ProgressView().tint(.white) }
                                else { Text("ENTRAR").fontWeight(.bold) }
                            }.frame(maxWidth: .infinity).padding(16)
                            .background(Color.red).foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }.disabled(busy || login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center) }
                    }.padding(28).frame(maxWidth: 420)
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
            var request = URLRequest(url: URL(string: "https://pastebin.com/raw/Yx6CZ8Sm")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(identifier: "America/Sao_Paulo")
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.isLenient = false
            let today = formatter.string(from: Date())
            let matches = payload.usuarios.filter { $0.login == value }
            guard matches.count == 1, let license = matches.first, license.ativo,
                  let expiry = formatter.date(from: license.validade), formatter.string(from: expiry) == license.validade,
                  license.validade >= today else {
                authorized = false
                savedLogin = ""
                message = "Login inválido, desativado ou expirado."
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
