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
                    RadialGradient(colors: [Color.red.opacity(0.23), .black], center: .top, startRadius: 5, endRadius: 420).ignoresSafeArea()
                    ScrollView {
                        VStack(spacing: 24) {
                            HStack(spacing: 7) {
                                Circle().fill(Color.red).frame(width: 6, height: 6).shadow(color: .red, radius: 6)
                                Text("PRIVATE ACCESS").font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(3)
                            }.foregroundColor(.red)
                            ZStack {
                                RoundedRectangle(cornerRadius: 24).fill(Color.red.opacity(0.08)).frame(width: 86, height: 86)
                                RoundedRectangle(cornerRadius: 24).stroke(Color.red.opacity(0.8), lineWidth: 1).frame(width: 86, height: 86).shadow(color: .red, radius: 12)
                                Image(systemName: "lock.shield.fill").font(.system(size: 40, weight: .semibold)).foregroundColor(.red).shadow(color: .red.opacity(0.7), radius: 8)
                            }
                            VStack(spacing: 7) {
                                Text("TEUS7X").font(.system(size: 42, weight: .black, design: .rounded)).italic().tracking(3).foregroundColor(.red).shadow(color: .red.opacity(0.65), radius: 12)
                                Text("SISTEMA DE ACESSO").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(3).foregroundColor(.gray)
                            }
                            VStack(alignment: .leading, spacing: 15) {
                                Text("LOGIN").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(2).foregroundColor(.red)
                                HStack(spacing: 12) {
                                    Image(systemName: "person.crop.circle").foregroundColor(.red)
                                    TextField("Insira seu login", text: $login)
                                        .textInputAutocapitalization(.never).autocorrectionDisabled(true)
                                        .foregroundColor(.white).disabled(busy).onSubmit { submit() }
                                }.padding(16).background(Color.black.opacity(0.7))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.45), lineWidth: 1))
                                Button(action: submit) {
                                    HStack {
                                        Spacer()
                                        if busy { ProgressView().tint(.white) }
                                        else { Text("ENTRAR").font(.system(size: 15, weight: .black, design: .rounded)).tracking(2) }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                                    }.padding(16).foregroundColor(.white)
                                        .background(LinearGradient(colors: [.red, Color(red: 0.55, green: 0, blue: 0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .clipShape(RoundedRectangle(cornerRadius: 10)).shadow(color: .red.opacity(0.4), radius: 9)
                                }.disabled(busy || login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
                            }.padding(20).background(Color(red: 0.055, green: 0.025, blue: 0.03))
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.red.opacity(0.35), lineWidth: 1))
                            Text("ACESSO EXCLUSIVO  /  TEUS7X").font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(2).foregroundColor(.gray)
                        }.padding(.horizontal, 28).padding(.vertical, 40).frame(maxWidth: 420).frame(maxWidth: .infinity)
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
