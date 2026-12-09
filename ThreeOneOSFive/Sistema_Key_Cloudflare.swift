import SwiftUI
import UIKit

struct LicenseExpiryKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    var licenseExpiry: Date? {
        get { self[LicenseExpiryKey.self] }
        set { self[LicenseExpiryKey.self] = newValue }
    }
}

/// Gate de licenciamento independente para apps SwiftUI convencionais.
/// Use: LicenseGateCloudflare { SuaTelaPrincipal() }
struct LicenseGateCloudflare<Content: View>: View {
    @AppStorage("license.savedKey") private var savedKey = ""
    @Environment(\.scenePhase) private var scenePhase

    @State private var key = ""
    @State private var authorized = false
    @State private var expiryDate: Date?
    @State private var busy = false
    @State private var message = ""
    @State private var activeUsers: Int?

    private let content: () -> Content
    private let endpoint = URL(string: "https://teus7x-api.ms6719987.workers.dev/validate")!

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    private struct ValidationRequest: Encodable {
        let key: String
        let device: String
    }

    private struct ValidationResponse: Decodable {
        let valido: Bool?
        let expires: Double?
        let erro: String?
    }

    var body: some View {
        Group {
            if authorized {
                content().environment(\.licenseExpiry, expiryDate)
            } else {
                loginScreen
            }
        }
        .task {
            key = savedKey
            if !savedKey.isEmpty {
                await validate(savedKey)
            }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                } catch {
                    return
                }
                if scenePhase == .active && authorized && !busy {
                    await validate(savedKey)
                }
            }
        }
        .task(id: expiryDate) {
            guard let deadline = expiryDate else { return }
            while !Task.isCancelled {
                if Date() >= deadline {
                    authorized = false
                    savedKey = ""
                    message = "Key expirada"
                    return
                }
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && authorized && !busy {
                Task { await validate(savedKey) }
            }
        }
    }

    private let accent = Color(red: 1, green: 0.025, blue: 0.035)
    private let buttonRed = Color(red: 0.64, green: 0.012, blue: 0.025)

    // The public statistics route must be provided by the licensing server.
    private var statsEndpoint: URL {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "TeusActiveUsersURL") as? String,
           let url = URL(string: configured), url.scheme == "https", url.host != nil {
            return url
        }
        return endpoint.deletingLastPathComponent().appendingPathComponent("stats")
    }

    private struct StatsResponse: Decodable {
        let activeUsers: Int?
        let active_users: Int?
        let usuariosAtivos: Int?

        var count: Int? {
            guard let value = activeUsers ?? active_users ?? usuariosAtivos, value >= 0 else { return nil }
            return value
        }
    }

    private var loginScreen: some View {
        GeometryReader { geometry in
            let fullHeight = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            let controlWidth = min(geometry.size.width * 0.86, 440)
            ZStack {
                Color.black.ignoresSafeArea()
                GeometryReader { artGeometry in
                    Image("TeusLoginHero")
                        .resizable()
                        .scaledToFill()
                        .frame(width: artGeometry.size.width, height: artGeometry.size.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
                .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 0) {
                        loginPanel
                            .frame(width: controlWidth)
                            .padding(.top, max(16, fullHeight * 0.627 - geometry.safeAreaInsets.top))
                        loginFooter
                            .frame(width: controlWidth * 0.88)
                            .padding(.top, 26)
                        if !message.isEmpty {
                            Text(message)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(10)
                                .frame(width: controlWidth)
                                .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 8))
                                .padding(.top, 8)
                                .accessibilityLabel(message)
                        }
                    }
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .accessibilityLabel("TEUS7X External")
            }
        }
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                if scenePhase == .active { await refreshActiveUsers() }
                do {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                } catch { return }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await refreshActiveUsers() } }
        }
    }

    private var loginPanel: some View {
        VStack(spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "key.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Rectangle()
                    .fill(accent.opacity(0.9))
                    .frame(width: 1, height: 23)
                    .accessibilityHidden(true)
                TextField("", text: $key, prompt: Text("INSIRA SUA KEY").foregroundColor(.gray))
                    .font(.system(size: 15, weight: .bold))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled(true)
                    .foregroundColor(.white)
                    .tint(accent)
                    .submitLabel(.go)
                    .disabled(busy)
                    .accessibilityLabel("Insira sua key")
                    .onSubmit { submit() }
            }
            .padding(.horizontal, 15)
            .frame(height: 53)
            .background(.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(accent, lineWidth: 1.6))

            Button(action: submit) {
                HStack(spacing: 10) {
                    if busy {
                        ProgressView().tint(.white)
                        Text("VALIDANDO")
                    } else {
                        Text("ENTRAR")
                        Image(systemName: "chevron.right.2")
                            .font(.system(size: 19, weight: .heavy))
                    }
                }
                .font(.system(size: 23, weight: .black).italic())
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(buttonRed, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(busy ? 0.75 : 1)
            .padding(.horizontal, 5)
        }
    }

    private var loginFooter: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.3.fill")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Rectangle()
                .fill(accent)
                .frame(width: 1, height: 19)
                .accessibilityHidden(true)
            Text("USUÁRIOS ATIVOS:")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(activeUsers.map { $0.formatted() } ?? "—")
                .font(.system(size: 19, weight: .black))
                .monospacedDigit()
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity)
        .frame(height: 39)
        .background(LoginCutShape(cut: 13).fill(.black.opacity(0.94)))
        .overlay(LoginCutShape(cut: 13).stroke(accent, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(activeUsers.map { "Usuários ativos: \($0)" } ?? "Usuários ativos: indisponível")
    }

    @MainActor
    private func refreshActiveUsers() async {
        do {
            var request = URLRequest(url: statsEndpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                activeUsers = nil
                return
            }
            activeUsers = try JSONDecoder().decode(StatsResponse.self, from: data).count
        } catch {
            if !Task.isCancelled { activeUsers = nil }
        }
    }

    private struct LoginCutShape: Shape {
        let cut: CGFloat

        func path(in rect: CGRect) -> Path {
            let c = min(cut, min(rect.width, rect.height) / 2)
            var p = Path()
            p.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
            p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
            p.closeSubpath()
            return p
        }
    }

    private func submit() {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !value.isEmpty else { return }
        Task { await validate(value) }
    }

    @MainActor
    private func validate(_ value: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }

        guard let deviceID = UIDevice.current.identifierForVendor?.uuidString else {
            authorized = false
            message = "Não foi possível identificar este dispositivo."
            return
        }

        do {
            var request = URLRequest(
                url: endpoint,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 15
            )
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(
                ValidationRequest(key: value, device: deviceID)
            )

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            let result = try JSONDecoder().decode(ValidationResponse.self, from: data)

            guard http.statusCode == 200, result.valido == true else {
                authorized = false
                expiryDate = nil
                savedKey = ""
                message = result.erro ?? "Key inválida, bloqueada ou vinculada a outro dispositivo."
                return
            }

            guard let expiresMilliseconds = result.expires,
                  expiresMilliseconds.isFinite,
                  expiresMilliseconds > 0 else {
                authorized = false
                expiryDate = nil
                savedKey = ""
                message = "O servidor não retornou uma validade válida."
                return
            }

            let deadline = Date(timeIntervalSince1970: expiresMilliseconds / 1000)
            guard deadline > Date() else {
                authorized = false
                expiryDate = nil
                savedKey = ""
                message = "Key expirada."
                return
            }

            expiryDate = deadline
            savedKey = value
            key = value
            message = ""
            authorized = true
        } catch {
            authorized = false
            expiryDate = nil
            message = "Não foi possível verificar a Key. Verifique sua conexão e tente novamente."
        }
    }
}
