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

    private let accent = Color(red: 1, green: 0.035, blue: 0.075)
    private let deepRed = Color(red: 0.33, green: 0.006, blue: 0.025)

    private var loginScreen: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                RadialGradient(colors: [deepRed.opacity(0.5), .black],
                               center: .topTrailing, startRadius: 0, endRadius: 430)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Image("TeusLoginHero")
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 460)
                            .accessibilityLabel("TEUS7X — Acesso premium")
                            .mask(
                                LinearGradient(stops: [
                                    .init(color: .white, location: 0),
                                    .init(color: .white, location: 0.965),
                                    .init(color: .clear, location: 1)
                                ], startPoint: .top, endPoint: .bottom)
                            )
                        loginPanel
                            .padding(.horizontal, 22)
                            .padding(.top, 12)
                            .frame(maxWidth: 460)
                        Spacer(minLength: 24)
                        loginFooter
                            .padding(.horizontal, 22)
                            .padding(.bottom, 12)
                            .frame(maxWidth: 460)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geometry.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var loginPanel: some View {
        VStack(spacing: 16) {
            Text("ACESSO POR KEY")
                .font(.system(size: 17, weight: .black))
                .tracking(1.8)
                .foregroundStyle(.white)
                .padding(.top, 30)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(accent.opacity(0.85))
                    .accessibilityHidden(true)
                TextField("", text: $key, prompt: Text("Digite sua key").foregroundColor(.gray))
                    .font(.system(size: 16, weight: .medium))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled(true)
                    .foregroundColor(.white)
                    .tint(accent)
                    .submitLabel(.go)
                    .disabled(busy)
                    .accessibilityLabel("Digite sua key")
                    .onSubmit { submit() }
            }
            .padding(.horizontal, 15)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.055), deepRed.opacity(0.24)],
                                         startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(accent.opacity(0.8), lineWidth: 1))

            Text("A key será salva automaticamente após o primeiro login.")
                .font(.system(size: 11, weight: .medium, design: .default).italic())
                .foregroundStyle(.white.opacity(0.68))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: submit) {
                ZStack {
                    LoginCutShape(cut: 9)
                        .fill(LinearGradient(colors: [deepRed, accent.opacity(0.83), deepRed],
                                             startPoint: .top, endPoint: .bottom))
                    LoginCutShape(cut: 9)
                        .stroke(LinearGradient(colors: [accent, .white.opacity(0.85), accent],
                                               startPoint: .leading, endPoint: .trailing), lineWidth: 1.2)
                    HStack(spacing: 12) {
                        if busy {
                            ProgressView().tint(.white)
                            Text("VALIDANDO")
                        } else {
                            Text("ENTRAR")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 17, weight: .heavy))
                        }
                    }
                    .font(.system(size: 20, weight: .black).italic())
                    .tracking(1.5)
                    .foregroundColor(.white)
                }
                .frame(height: 54)
                .shadow(color: accent.opacity(0.42), radius: 11)
            }
            .buttonStyle(.plain)
            .disabled(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.70 : 1)

            if !message.isEmpty {
                Text(message)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(accent)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(accent)
                Text("Validação segura")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
            }
            .padding(.top, 3)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .background {
            LoginCutShape(cut: 25)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.025, blue: 0.035), .black, deepRed.opacity(0.55)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(LoginCutShape(cut: 25).stroke(accent.opacity(0.82), lineWidth: 1))
                .shadow(color: accent.opacity(0.19), radius: 14)
        }
        .overlay(alignment: .top) {
            ZStack {
                LoginCutShape(cut: 12)
                    .fill(LinearGradient(colors: [.black, deepRed], startPoint: .top, endPoint: .bottom))
                LoginCutShape(cut: 12).stroke(accent, lineWidth: 1)
                Image(systemName: "key.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(accent)
                    .shadow(color: accent.opacity(0.8), radius: 8)
            }
            .frame(width: 74, height: 56)
            .offset(y: -29)
            .accessibilityHidden(true)
        }
    }

    private var loginFooter: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(accent)
                .frame(width: 7, height: 7)
                .shadow(color: accent, radius: 4)
                .accessibilityHidden(true)
            Text("Validação online")
                .font(.system(size: 11, weight: .medium))
            Spacer()
            Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 17)
        .frame(height: 34)
        .background(LoginCutShape(cut: 10).fill(deepRed.opacity(0.24)))
        .overlay(LoginCutShape(cut: 10).stroke(accent.opacity(0.45), lineWidth: 0.8))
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
