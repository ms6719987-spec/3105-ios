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

struct LicenseGate<Content: View>: View {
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
