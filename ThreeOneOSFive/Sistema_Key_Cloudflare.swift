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

    private var loginScreen: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                LinearGradient(
                    colors: [
                        Color(red: 0.045, green: 0.025, blue: 0.03),
                        Color(red: 0.14, green: 0.035, blue: 0.025),
                        .black
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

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
                                .tracking(4)
                                .foregroundColor(Color(red: 1, green: 0.15, blue: 0.2))

                            Text("ENTRAR NA SUA CONTA")
                                .font(.system(size: 12, weight: .semibold))
                                .tracking(2.5)
                                .foregroundColor(.white.opacity(0.7))

                            VStack(spacing: 14) {
                                HStack(spacing: 14) {
                                    Image(systemName: "lock.fill")
                                        .foregroundColor(Color(red: 1, green: 0.25, blue: 0.28))
                                    TextField("Key", text: $key)
                                        .textInputAutocapitalization(.characters)
                                        .autocorrectionDisabled(true)
                                        .foregroundColor(.white)
                                        .disabled(busy)
                                        .onSubmit { submit() }
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 48)
                                .background(Color.white.opacity(0.065))
                                .clipShape(RoundedRectangle(cornerRadius: 15))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15)
                                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                )

                                Button(action: submit) {
                                    HStack {
                                        if busy {
                                            ProgressView().tint(.white)
                                        } else {
                                            Text("ENTRAR")
                                                .font(.system(size: 15, weight: .bold))
                                                .tracking(2)
                                        }
                                        Spacer()
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 17, weight: .semibold))
                                    }
                                    .padding(.horizontal, 18)
                                    .frame(height: 52)
                                    .foregroundColor(.white)
                                    .background(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 1, green: 0.22, blue: 0.27),
                                                Color(red: 0.63, green: 0.015, blue: 0.035)
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                                }
                                .disabled(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                if !message.isEmpty {
                                    Text(message)
                                        .font(.footnote)
                                        .foregroundColor(.red)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(20)
                            .background(Color.black.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22)
                                    .stroke(Color.red.opacity(0.25), lineWidth: 1)
                            )
                        }
                        .frame(maxWidth: 420)

                        Spacer(minLength: 32)
                        Text("© Teus ios")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(red: 1, green: 0.28, blue: 0.3))
                            .padding(.bottom, 20)
                    }
                    .padding(.horizontal, 26)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geometry.size.height)
                }
                .scrollIndicators(.hidden)
            }
        }
        .preferredColorScheme(.dark)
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
