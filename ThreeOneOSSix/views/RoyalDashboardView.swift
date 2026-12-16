import CryptoKit
import SwiftUI
import UIKit
import AVFoundation

struct RoyalDashboardView: View {
    @Environment(\.licenseExpiry) private var licenseExpiry
    @EnvironmentObject private var store: PatchProjectStore
    @ObservedObject private var sync = RecursosOnlineSync.shared
    @AppStorage("license.savedKey") private var savedKey = ""
    @State private var importing = false
    @State private var selectedCategory = "FF NORMAL"
    @State private var workingIDs = Set<UUID>()
    @State private var actionError: String?
    @State private var actionSuccess: String?

    private let red = Color(red: 1, green: 0, blue: 0)
    private let panel = Color.clear
    private let outline = Color(red: 0.26, green: 0.035, blue: 0.055)
    private let categories: [(String, String)] = [("FF NORMAL", "crown.fill"), ("FF MAX", "crown.fill"), ("HOLOGRAMA", "gamecontroller.fill"), ("TEXTURA", "gearshape.fill")]

    private func font(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }

    private func textureName(_ item: PatchLibraryItem) -> String? {
        let names = [item.packageURL.deletingPathExtension().lastPathComponent, item.project?.name ?? ""]
        for name in names {
            let normalized = name.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
            switch normalized {
            case "persdimitri": return "PERS - DIMITRI"
            case "persalok22": return "PERS - ALOK 22"
            case "persalok2": return "PERS - ALOK 2"
            case "perssantino2", "perssantino": return "PERS - SANTINO"
            default: continue
            }
        }
        return nil
    }

    private func displayName(_ item: PatchLibraryItem) -> String {
        if let name = textureName(item) { return name }
        let original = nomeOnline(item) ?? item.project?.name ?? item.packageURL.deletingPathExtension().lastPathComponent
        return original
            .replacingOccurrences(of: "├ç", with: "Ç")
            .replacingOccurrences(of: "PESCOC╠ºO", with: "PESCOÇO")
            .replacingOccurrences(of: "PESCOÇO", with: "PESCOÇO")
            .precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: #"(?i)(?:\s*[-–—_/]\s*|\s+)(?:FFTH|FFMAX|MAX)\s*[-–—_]*\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isTextureDirectory(_ path: String) -> Bool {
        let expected = "documents/contentcache/optional/ios/optionalavatarres/gameassetbundles/"
        let normalized = path.replacingOccurrences(of: "\\", with: "/").lowercased()
        let marker = normalized.range(of: expected)
        guard let marker else { return false }
        return marker.lowerBound == normalized.startIndex && normalized.count > expected.count
    }

    private func matchesCategory(_ item: PatchLibraryItem) -> Bool {
        guard let project = item.project else { return false }
        let paths = project.rules.map(\.relativePath) + project.directories.map(\.relativePath)
        if selectedCategory == "TEXTURA" { return paths.contains(where: Self.isTextureDirectory) }
        if selectedCategory == "HOLOGRAMA" {
            return paths.contains { ("/" + $0.lowercased() + "/").contains("/documents/contentcache/optional/ios/gameassetbundles/shaders.bmhrmcsrcu9zirdgeggtmr1deoc~3d/") }
        }
        guard selectedCategory == "FF NORMAL" || selectedCategory == "FF MAX" else { return false }
        let expected = selectedCategory == "FF NORMAL" ? "assetindexer.dpzcmlmuumo4oalw5h6onbhz1ei~3d" : "assetindexer.jv5ox4jagwmtes~2bqunuamjqr5s8~3d"
        return paths.contains { $0.lowercased().split(separator: "/").contains(Substring(expected)) }
    }

    private func nomeOnline(_ item: PatchLibraryItem) -> String? {
        item.origin?.repositoryName == "KV 3106" ? sync.onlineNames[item.id] : nil
    }

    private func sincronizacaoAutomatica() async {
        sync.deveConferirServidor = true
        defer { sync.deveConferirServidor = false }
        await atualizar(false)
    }

    @MainActor private func atualizar(_ manual: Bool) async {
        guard !importing, !sync.carregando, manual || !sync.iniciado || sync.deveConferirServidor else { return }
        guard !savedKey.isEmpty, let device = UIDevice.current.identifierForVendor?.uuidString else {
            sync.aviso("Valide sua key antes de atualizar.")
            return
        }
        importing = true
        defer { importing = false }
        let anterior = sync.revisao3106
        await sync.atualizar(projeto: "3106", key: savedKey, device: device, manual: manual)
        guard sync.revisao3106 != anterior, sync.catalogoCompleto else { return }
        var names = [UUID:String]()
        var completo = true
        var pendentes = [String]()
        do {
            while store.isBusy || store.passwordRequest != nil { try await Task.sleep(nanoseconds: 100_000_000) }
            for url in sync.pacotes3106 {
                try Task.checkCancellation()
                let data = try PatchProjectLibrary.readPackage(at: url)
                let id = try PatchPackageCodec.inspect(data).packageID
                guard names[id] == nil else { sync.aviso("Identificador de pacote duplicado."); return }
                names[id] = url.deletingPathExtension().lastPathComponent
                if let item = store.items.first(where: { $0.id == id }) {
                    if try PatchProjectLibrary.readPackage(at: item.packageURL) == data {
                        if !sync.gerenciado(item), !item.isAuthorCopy, !isFileActive(item) {
                            let origin = sync.origem(data)
                            guard store.importPackage(data: data, origin: origin) else { completo = false; pendentes.append(url.lastPathComponent); continue }
                            while store.isBusy || store.passwordRequest != nil { try await Task.sleep(nanoseconds: 100_000_000) }
                            if !store.items.contains(where: { $0.id == id && $0.origin == origin }) { completo = false; pendentes.append(url.lastPathComponent) }
                        }
                        continue
                    }
                    guard sync.gerenciado(item), !isFileActive(item), !workingIDs.contains(id) else {
                        sync.pendente()
                        completo = false
                        continue
                    }
                }
                let origin = sync.origem(data)
                guard store.importPackage(data: data, origin: origin) else { completo = false; pendentes.append(url.lastPathComponent); continue }
                while store.isBusy || store.passwordRequest != nil { try await Task.sleep(nanoseconds: 100_000_000) }
                if !store.items.contains(where: { $0.id == id && $0.origin == origin }) {
                    completo = false
                    pendentes.append(url.lastPathComponent)
                }
            }
            if !pendentes.isEmpty {
                sync.aviso("Importação pendente (\(pendentes.count) de \(names.count)): " + pendentes.joined(separator: ", "))
            }
            sync.onlineNames = names
            try Task.checkCancellation()
            if completo && !store.isBusy {
                var changed = false
                for item in store.items where names[item.id] == nil && sync.gerenciado(item) {
                    guard !workingIDs.contains(item.id), !isFileActive(item) else { sync.pendente(); continue }
                    do { try PatchProjectLibrary.delete(item); changed = true }
                    catch { sync.aviso(error.localizedDescription) }
                }
                if changed { store.reload() }
            }
            sync.iniciado = true
        } catch { sync.aviso(error.localizedDescription) }
    }

    private var listedFiles: [PatchLibraryItem] {
        return store.items.filter { matchesCategory($0) }
            .sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                TeusOrbitalSky(showTopGlow: false)
                ScrollView {
                    VStack(spacing: 22) {
                        statusPanel
                        categoryPanel
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 54)
                    .padding(.bottom, 112)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .patchStorePresentation(store)
            .task {
                await sincronizacaoAutomatica()
            }
            .alert(actionSuccess != nil ? "FEITO" : "Arquivo", isPresented: Binding(
                get: { actionError != nil || actionSuccess != nil },
                set: { if !$0 { actionError = nil; actionSuccess = nil } }
            )) {
                Button("OK", role: .cancel) { actionError = nil; actionSuccess = nil }
            } message: {
                Text(actionSuccess ?? actionError ?? "")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func heading(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(red)
                .frame(width: 55, height: 55)
                .background(red.opacity(0.12), in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(outline))
            Text(title).font(font(18)).tracking(2).foregroundStyle(.white)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Circle().fill(red).frame(width: 8, height: 8)
        }
    }

    private var deviceModelName: String {
        var info = utsname()
        uname(&info)
        let identifier = withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        let models: [String: String] = [
            "iPhone10,1": "iPhone 8", "iPhone10,4": "iPhone 8",
            "iPhone10,2": "iPhone 8 Plus", "iPhone10,5": "iPhone 8 Plus",
            "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2ª geração)",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,6": "iPhone SE (3ª geração)",
            "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
            "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air"
        ]
        if identifier == "x86_64" || identifier == "arm64" { return "Simulador iOS" }
        return models[identifier] ?? identifier
    }

    private var statusPanel: some View {
        VStack(spacing: 18) {
            HStack {
                Text("STATUS DO DISPOSITIVO").font(font(17)).tracking(2)
                Spacer()
                Circle().fill(red).frame(width: 9, height: 9)
            }
            statusRow("iphone.gen3", "Modelo", deviceModelName, red)
            statusRow("checkmark.seal.fill", "Suporte", "SUPORTADO", .green)
            statusRow("lock.shield.fill", "Version", "iOS \(UIDevice.current.systemVersion)", .green)
            if let deadline = licenseExpiry {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = Int(max(0, deadline.timeIntervalSince(context.date)).rounded(.up))
                    let days = seconds / 86400
                    let hours = (seconds % 86400) / 3600
                    let minutes = (seconds % 3600) / 60
                    let remainder = seconds % 60
                    statusRow("clock.fill", "Validade", String(format: "%dd %02dh %02dm %02ds", days, hours, minutes, remainder), red)
                }
            }
        }
        .padding(20)
        .background(panel, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(outline, lineWidth: 1.2))
    }

    private func statusRow(_ symbol: String, _ label: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 15) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 53, height: 53)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(outline))
            Text(label).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Color(white: 0.72))
            Spacer(minLength: 4)
            Text(value).font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(label == "Suporte" ? tint : .white).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var categoryPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(categories, id: \.0) { item in
                    Button { selectedCategory = item.0 } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.1).font(.system(size: 13, weight: .bold))
                            Text(item.0).font(.system(size: 12, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(selectedCategory == item.0 ? Color.white : Color.gray)
                        .padding(.horizontal, 6)
                        .frame(height: 46)
                        .padding(.horizontal, 10)
                        .background(selectedCategory == item.0 ? red : Color(white: 0.06), in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
            }
            if selectedCategory == "FF NORMAL" || selectedCategory == "FF MAX" {
                HStack(alignment: .center, spacing: 12) {
                    Capsule()
                        .fill(red)
                        .frame(width: 4, height: 46)
                        .accessibilityHidden(true)
                    Text("Entre no jogo até 40%, volte aqui e ative o patch escolhido. Retorne ao jogo e espere chegar ao lobby; quando chegar, volte aqui, desative o patch e retorne ao jogo.")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(white: 0.90))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(Color(white: 0.035), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(outline, lineWidth: 1))
            }
            if listedFiles.isEmpty {
                Text("Nenhum arquivo .3106 disponível para \(selectedCategory).")
                    .font(font(12)).foregroundStyle(.gray)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(listedFiles) { item in
                        Button { toggleFile(item) } label: {
                            HStack(spacing: 14) {
                                let photo = selectedCategory == "TEXTURA" ? nomeOnline(item).flatMap { sync.skin($0 + ".3106") } : nil
                                let title = photo?.titulo ?? ""
                                CatalogSkinIcon(photo: photo, texture: selectedCategory == "TEXTURA")
                                    .padding(2)
                                    .frame(width: selectedCategory == "TEXTURA" ? 64 : 47, height: selectedCategory == "TEXTURA" ? 80 : 47)
                                    .background(Color.black,
                                                in: RoundedRectangle(cornerRadius: 11))
                                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(outline.opacity(selectedCategory == "TEXTURA" ? 0 : 1)))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(title.isEmpty ? (displayName(item) == "PERS - ALOK 22" ? "PERS - ALOK 2" : displayName(item)) : title).font(.system(size: 14, weight: .black, design: .rounded)).tracking(0.3).foregroundStyle(.white)
                                        .lineLimit(3).multilineTextAlignment(.leading)
                                    Text(selectedCategory == "TEXTURA" ? "SKIN / TEXTURAS" : selectedCategory).font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(2).foregroundStyle(red)
                                }
                                Spacer(minLength: 4)
                                if workingIDs.contains(item.id) {
                                    ProgressView().tint(red)
                                } else {
                                    Image(systemName: isFileActive(item) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 27, weight: .medium))
                                        .foregroundStyle(isFileActive(item) ? red : .gray.opacity(0.6))
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: selectedCategory == "TEXTURA" ? 100 : 82)
                            .background(.black, in: RoundedRectangle(cornerRadius: 20))
                                .overlay {
                                    TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
                                        let angle = Angle.degrees(SharedLEDClock.phase(at: timeline.date) * 360)
                                        let led = AngularGradient(
                                            gradient: Gradient(stops: [
                                                .init(color: outline, location: 0),
                                                .init(color: outline, location: 0.79),
                                                .init(color: red.opacity(0.65), location: 0.88),
                                                .init(color: red.opacity(0.85), location: 0.92),
                                                .init(color: outline, location: 1)
                                            ]), center: .center, angle: angle)
                                        RoundedRectangle(cornerRadius: 20)
                                            .strokeBorder(led, lineWidth: 1.2)
                                            .shadow(color: red.opacity(0.15), radius: 1.5)
                                    }
                                    .allowsHitTesting(false)
                                }
                        }.buttonStyle(.plain)
                        .disabled(importing || !workingIDs.isEmpty)
                    }
                }
            }
            Button {
                Task { await atualizar(true) }
            } label: {
                HStack(spacing: 8) {
                    if importing { ProgressView().tint(.red) }
                    else { Image(systemName: "arrow.clockwise") }
                    Text(importing ? "Atualizando…" : "Atualizar")
                }
                .font(.headline).foregroundStyle(.red)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(importing || store.isBusy || !workingIDs.isEmpty)
            if !sync.erro.isEmpty { Text(sync.erro).font(.caption).foregroundStyle(.red) }
            CommunityLinksButton()
        }
        .padding(20)
        .background(panel, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(outline, lineWidth: 1.2))
    }

    private func isFileActive(_ item: PatchLibraryItem) -> Bool {
        DevicePatchService.latestReceipt(projectID: item.id) != nil
    }

    @MainActor
    private func speak(_ message: String) {
        DashboardVoicePrompts.shared.enqueue(message)
    }

    @MainActor
    private func toggleFile(_ item: PatchLibraryItem) {
        guard workingIDs.isEmpty, !importing else { return }
        if item.isLocked {
            store.requestUnlock(for: item)
            return
        }
        workingIDs.insert(item.id)
        let activeReceipt = DevicePatchService.latestReceipt(projectID: item.id)
        if activeReceipt == nil {
            speak("Aguarde")
        }
        Task.detached(priority: .userInitiated) {
            do {
                if let receipt = activeReceipt {
                    try DevicePatchService.restore(receipt: receipt, allowChangedTargets: false)
                } else {
                    guard let baseProject = item.project else {
                        throw NSError(domain: "Injetor", code: 1, userInfo: [NSLocalizedDescriptionKey: "Arquivo indisponível."])
                    }
                    let project = item.summary.schemaVersion >= 2 && item.canInspectContents
                        ? try PatchProjectLibrary.synchronizeWorkspace(item: item)
                        : baseProject
                    _ = try DevicePatchService.apply(project: project)
                }
                await MainActor.run {
                    workingIDs.remove(item.id)
                    store.reload()
                    actionSuccess = activeReceipt == nil ? "ARQUIVO ATIVADO COM SUCESSO" : "ARQUIVO DESATIVADO COM SUCESSO"
                    speak(activeReceipt == nil ? "HS ativado" : "HS desativado")
                }
            } catch {
                await MainActor.run {
                    workingIDs.remove(item.id)
                    actionError = error.localizedDescription
                }
            }
        }
    }

    private var launchPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("arrow.up.right.square.fill", "LAUNCH GAME")
            HStack(spacing: 12) {
                launchButton("FF NORMAL", scheme: "freefire://")
                launchButton("FF MAX", scheme: "freefiremax://")
            }
        }
        .padding(20)
        .background(panel, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(outline, lineWidth: 1.2))
    }

    private func launchButton(_ title: String, scheme: String) -> some View {
        Button {
            guard let url = URL(string: scheme) else { return }
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        } label: {
            Label(title, systemImage: "play.fill")
                .font(font(14)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 58)
                .background(red.opacity(0.07), in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(outline, lineWidth: 1.3))
        }.buttonStyle(.plain)
    }
}

private enum SharedLEDClock {
    static func phase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.0) / 3.0
    }
}

// Prefer the best installed Brazilian Portuguese voice, with bundled audio as a fallback.
@MainActor
private final class DashboardVoicePrompts: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = DashboardVoicePrompts()
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var utterance: AVSpeechUtterance?
    private var currentName: String?
    private var pending: [String] = []
    private var sessionActive = false
    private var startWatchdog: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func enqueue(_ message: String) {
        switch message {
        case "Aguarde": pending.append("aguarde")
        case "HS ativado": pending.append("hs_ativado")
        case "HS desativado": pending.append("hs_desativado")
        default: return
        }
        if currentName == nil { playNext() }
    }

    private func preferredVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().replacingOccurrences(of: "_", with: "-") == "pt-br" }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "pt-BR")
    }

    private func activateSession() throws {
        if !sessionActive {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
            sessionActive = true
        }
    }

    private func playNext() {
        startWatchdog?.cancel()
        startWatchdog = nil
        player = nil
        utterance = nil
        currentName = nil
        guard !pending.isEmpty else {
            if sessionActive {
                try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
                sessionActive = false
            }
            return
        }
        let name = pending.removeFirst()
        currentName = name
        do {
            try activateSession()
            if let voice = preferredVoice() {
                let phrase: String
                switch name {
                case "aguarde": phrase = "Aguarde."
                case "hs_ativado": phrase = "Agá ésse ativado."
                default: phrase = "Agá ésse desativado."
                }
                let next = AVSpeechUtterance(string: phrase)
                next.voice = voice
                next.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
                next.pitchMultiplier = 1.0
                next.volume = 1.0
                utterance = next
                let id = ObjectIdentifier(next)
                synthesizer.speak(next)
                startWatchdog = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard !Task.isCancelled, let self, let current = self.utterance,
                          ObjectIdentifier(current) == id else { return }
                    self.fallbackToClip()
                }
                return
            }
        } catch {
            NSLog("Voice session error: %@", error.localizedDescription)
        }
        fallbackToClip()
    }

    private func fallbackToClip() {
        startWatchdog?.cancel()
        startWatchdog = nil
        utterance = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        guard let name = currentName,
              let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "VoicePrompts") else {
            playNext()
            return
        }
        do {
            try activateSession()
            let next = try AVAudioPlayer(contentsOf: url)
            next.delegate = self
            next.volume = 1.0
            next.prepareToPlay()
            player = next
            if next.play() { return }
        } catch {
            NSLog("Voice fallback error: %@", error.localizedDescription)
        }
        playNext()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.startWatchdog?.cancel()
            self.startWatchdog = nil
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.playNext()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.fallbackToClip()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
            self.playNext()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
            self.playNext()
        }
    }
}

@MainActor
final class RecursosOnlineSync: ObservableObject {
    static let shared = RecursosOnlineSync()
    @Published private(set) var nomes: [String] = []
    @Published private(set) var erro = ""
    @Published private(set) var carregando = false
    @Published var onlineNames: [UUID: String] = [:]
    func aviso(_ texto: String) { erro = texto }
    var iniciado = false
    private var ultimaConferencia: Date?
    var deveConferirServidor = false
    private(set) var catalogoCompleto = false
    func origem(_ data: Data) -> PatchPackageOrigin {
        PatchPackageOrigin(repositoryName: "KV 3106",
            repositoryURL: URL(string: "https://arquivos-api.teus7x.workers.dev/3106/catalogo")!,
            packageIdentifier: Data(SHA256.hash(data: data)).base64EncodedString())
    }
    func gerenciado(_ item: PatchLibraryItem) -> Bool {
        guard !item.isAuthorCopy, let fonte = item.origin, fonte.repositoryName == "KV 3106",
              let data = try? PatchProjectLibrary.readPackage(at: item.packageURL) else { return false }
        return fonte == origem(data)
    }
    func pendente() {
        let aviso = "Arquivo ativo ou local preservado. Desative os ativos e toque em Atualizar."
        if erro != aviso { erro = aviso }
    }
    private(set) var pacotes3106: [URL] = []
    @Published private(set) var revisao3106 = 0
    private struct EstadoVazio: Decodable {
        let app: String
        let vazio: Bool
    }
    private func confirmarVazio(_ app: String, key: String, device: String) async throws -> Bool {
        var req = URLRequest(url: URL(string: "https://teus7x-api.teus7x.workers.dev/validate")!,
                             cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["key":key, "device":device, "confirmarVazio":app])
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        let state = try JSONDecoder().decode(EstadoVazio.self, from: data)
        return state.app == app && state.vazio
    }
    private struct Item: Decodable { let nome: String }
    private struct VersaoPublicada: Decodable { let versao: String }

    struct SkinPhoto: Codable {
        let nome: String
        let titulo: String
        let jpg: Data
        let rev: String
    }
    private struct SkinDelta: Decodable {
        let rev: String
        let nome: String?
        let titulo: String?
        let jpg: Data?
    }
    private struct PhotoPage: Decodable {
        let fotos: [SkinDelta]
        let cursor: String?
    }
    private struct PhotoQuery: Encodable {
        let key: String
        let device: String
        let fotosApp: String
        let conhecidas: [String: Bool]
        let cursor: String?
    }
    @Published private var photos: [String: SkinPhoto] = [:]
    private var requestedPhotos = false
    private var photoJob: Task<Void, Never>?
    func skin(_ filename: String) -> SkinPhoto? {
        photos[filename.precomposedStringWithCanonicalMapping.lowercased()]
    }
    private func refreshPhotos(app: String, key: String, device: String, manual: Bool) {
        guard manual || !requestedPhotos else { return }
        requestedPhotos = true
        photoJob?.cancel()
        photoJob = Task { [weak self] in
            guard let self else { return }
            let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appendingPathComponent("skin-photos-" + app + ".json")
            if photos.isEmpty, let file, let raw = try? Data(contentsOf: file),
               let saved = try? JSONDecoder().decode([String: SkinPhoto].self, from: raw) {
                photos = saved
            }
            let prior = Dictionary(photos.values.map { ($0.rev, $0) }, uniquingKeysWith: { a, _ in a })
            var updated: [String: SkinPhoto] = [:]
            var cursor: String?
            var seen = Set<String>()
            do {
                repeat {
                    try Task.checkCancellation()
                    var req = URLRequest(url: URL(string: "https://teus7x-api.teus7x.workers.dev/validate")!,
                                         cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try JSONEncoder().encode(PhotoQuery(key: key, device: device, fotosApp: app,
                        conhecidas: prior.mapValues { _ in true }, cursor: cursor))
                    let (raw, response) = try await URLSession.shared.data(for: req)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                    let page = try JSONDecoder().decode(PhotoPage.self, from: raw)
                    for item in page.fotos {
                        let photo: SkinPhoto
                        if let cached = prior[item.rev] { photo = cached }
                        else if let nome = item.nome, let data = item.jpg, data.count <= 75000,
                                let image = UIImage(data: data), image.size.width == 256, image.size.height == 256 {
                            photo = SkinPhoto(nome: nome, titulo: item.titulo ?? "", jpg: data, rev: item.rev)
                        } else { throw URLError(.cannotDecodeContentData) }
                        updated[photo.nome.precomposedStringWithCanonicalMapping.lowercased()] = photo
                    }
                    cursor = page.cursor
                    if let cursor, !seen.insert(cursor).inserted { throw URLError(.badServerResponse) }
                } while cursor != nil
                try Task.checkCancellation()
                photos = updated
                if let file, let bytes = try? JSONEncoder().encode(updated) {
                    try? bytes.write(to: file, options: .atomic)
                }
            } catch {
                if !Task.isCancelled { requestedPhotos = false }
            }
        }
    }

    func atualizar(projeto: String, key: String, device: String, manual: Bool) async {
        guard !carregando, !key.isEmpty, !device.isEmpty, projeto == "3106" else { return }
        refreshPhotos(app: projeto, key: key, device: device, manual: manual)
        carregando = true
        catalogoCompleto = false
        erro = ""
        defer { carregando = false }
        do {
            let fm = FileManager.default
            let pasta = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("RecursosOnline", isDirectory: true).appendingPathComponent(projeto, isDirectory: true)
            try fm.createDirectory(at: pasta, withIntermediateDirectories: true)
            let indiceLocal = pasta.deletingLastPathComponent().appendingPathComponent(projeto + "-catalogo-v1.json")
            let base = URL(string: "https://arquivos-api.teus7x.workers.dev")!.appendingPathComponent(projeto)
            let obter: @Sendable (String) async throws -> Data = { nome in
                var request = URLRequest(url: base.appendingPathComponent(nome), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
                request.setValue(Data(key.utf8).base64EncodedString(), forHTTPHeaderField: "x-license-key")
                request.setValue(device, forHTTPHeaderField: "x-device-id")
                let (data, response) = try await URLSession.shared.data(for: request)
                if nome == "catalogo", (response as? HTTPURLResponse)?.statusCode == 409 {
                    return Data("[]".utf8) // A confirmação independente abaixo continua obrigatória.
                }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
                return data
            }
            let chaveVersao = "recursos.publicacao." + projeto
            let versao = try JSONDecoder().decode(VersaoPublicada.self, from: try await obter("versao")).versao
            guard !versao.isEmpty else { throw URLError(.cannotParseResponse) }
            let versaoIgual = UserDefaults.standard.string(forKey: chaveVersao) == versao
            let items = try JSONDecoder().decode([Item].self, from: try await obter("catalogo"))
            guard Set(items.map { $0.nome.lowercased() }).count == items.count,
                  items.allSatisfy({ !$0.nome.isEmpty && !$0.nome.contains("/") && !$0.nome.contains("\\") && !$0.nome.contains("\0") }) else {
                throw URLError(.cannotParseResponse)
            }
            if items.isEmpty {
                guard try await confirmarVazio(projeto, key: key, device: device) else {
                    erro = "Catálogo vazio ainda não confirmado pelo painel. Tente atualizar novamente."
                    return
                }
            }
            if !manual, versaoIgual,
               let rawIndex = try? Data(contentsOf: indiceLocal),
               let salvos = try? JSONDecoder().decode([String].self, from: rawIndex),
               Set(salvos) == Set(items.map { $0.nome }),
               salvos.allSatisfy({ fm.fileExists(atPath: pasta.appendingPathComponent($0).path) }) {
                let disponiveis = salvos.filter { nome in
                    !nome.isEmpty && nome != "." && nome != ".." &&
                    !nome.contains("/") && !nome.contains("\\") && !nome.contains("\0") &&
                    fm.fileExists(atPath: pasta.appendingPathComponent(nome).path)
                }
                nomes = disponiveis
                if projeto == "3106" {
                    catalogoCompleto = disponiveis.count == salvos.count
                    pacotes3106 = disponiveis.map { pasta.appendingPathComponent($0) }
                        .filter { $0.pathExtension.lowercased() == "3106" }
                    ultimaConferencia = Date()
                    revisao3106 += 1
                }
                if disponiveis.count != salvos.count {
                    erro = "Faltam arquivos locais. Toque em Atualizar."
                }
                return
            }
            let raiz = pasta.deletingLastPathComponent()
            let temporaria = raiz.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fm.createDirectory(at: temporaria, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: temporaria) }
            if !items.isEmpty && !items.contains(where: { $0.nome.lowercased().hasSuffix(".3106") }) {
                erro = "Nenhum pacote .3106 reconhecido. Catálogo anterior preservado."
                return
            }
            var baixados: [String] = []

            var falhas: [String] = []
            var fila: [String] = []
            var destinos = Set<String>()
            for item in items where item.nome.lowercased().hasSuffix(".3106") {
                try Task.checkCancellation()
                let nome = item.nome
                guard !nome.isEmpty, nome != ".", nome != "..", !nome.contains("/"),
                      !nome.contains("\\"), !nome.contains("\0"),
                      destinos.insert(nome.lowercased()).inserted else {
                    falhas.append(nome)
                    continue
                }
                fila.append(nome)
            }

            let baixar: @Sendable (String) async -> Bool = { nome in
                do {
                    try Task.checkCancellation()
                    let data = try await obter(nome)
                    try Task.checkCancellation()
                    let destino = temporaria.appendingPathComponent(nome)
                    if projeto == "3106" && destino.pathExtension.lowercased() == "3106" {
                        _ = try PatchPackageCodec.inspect(data)
                    }
                    try Task.checkCancellation()
                    try data.write(to: destino, options: .atomic)
                    return true
                } catch {
                    return false
                }
            }
            let pedidos = fila
            let sucessos = await withTaskGroup(of: (Int, Bool).self, returning: Set<Int>.self) { grupo in
                var ok = Set<Int>()
                var proximo = min(4, pedidos.count)
                for indice in 0..<proximo {
                    grupo.addTask { (indice, await baixar(pedidos[indice])) }
                }
                while let (indice, sucesso) = await grupo.next() {
                    if Task.isCancelled {
                        grupo.cancelAll()
                        break
                    }
                    if sucesso { ok.insert(indice) }
                    if proximo < pedidos.count {
                        let seguinte = proximo
                        proximo += 1
                        grupo.addTask { (seguinte, await baixar(pedidos[seguinte])) }
                    }
                }
                return ok
            }
            for (indice, nome) in pedidos.enumerated() {
                guard sucessos.contains(indice) else {
                    falhas.append(nome)
                    continue
                }
                baixados.append(nome)
            }
            try Task.checkCancellation()
            guard falhas.isEmpty else {
                erro = "Catálogo anterior mantido. Falha em " + falhas.joined(separator: ", ")
                return
            }
            let pacotes = baixados.filter { ($0 as NSString).pathExtension.lowercased() == "3106" }
            var ids = Set<UUID>()
            for nome in pacotes {
                let bytes = try PatchProjectLibrary.readPackage(at: temporaria.appendingPathComponent(nome))
                let id = try PatchPackageCodec.inspect(bytes).packageID
                guard ids.insert(id).inserted else {
                    erro = "Há dois pacotes com o mesmo identificador. Catálogo anterior mantido."
                    return
                }
            }
            let anterior = raiz.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: pasta, to: anterior)
            do {
                try fm.moveItem(at: temporaria, to: pasta)
                try JSONEncoder().encode(baixados).write(to: indiceLocal, options: .atomic)
            } catch {
                if fm.fileExists(atPath: pasta.path) { try? fm.moveItem(at: pasta, to: temporaria) }
                try? fm.moveItem(at: anterior, to: pasta)
                throw error
            }
            try? fm.removeItem(at: anterior)
            UserDefaults.standard.set(versao, forKey: chaveVersao)
            nomes = baixados.sorted()
            if projeto == "3106" {
                catalogoCompleto = true
                ultimaConferencia = Date()
                pacotes3106 = pacotes.map { pasta.appendingPathComponent($0) }
                revisao3106 += 1
            }
        } catch { erro = error.localizedDescription }
    }
}


private struct CommunityLinksButton: View {
    private struct Community: Identifiable {
        let name: String
        let url: URL
        var id: String { url.absoluteString }
        var icon: String {
            let host = url.host?.lowercased() ?? ""
            if host == "t.me" || host == "telegram.me" { return "paperplane.fill" }
            if host.hasSuffix("whatsapp.com") { return "phone.bubble.left.fill" }
            return "person.2.fill"
        }
    }

    private static let invitations: [(String,String)] = [
        ("Grupo de chat", "https://chat.whatsapp.com/GqofVhibOEC5xQOHjH9a17?s=cl&p=i&iam=2"),
        ("Canal de atualizações", "https://whatsapp.com/channel/0029VbDxKHz11ulJbTQFFV0P")
    ]

    private var groups: [Community] {
        Self.invitations.compactMap { name, link in
            guard let url = URL(string:link), url.scheme == "https", url.host != nil else { return nil }
            return Community(name:name,url:url)
        }
    }

    @State private var showing = false
    private let crimson = Color(red:0.87,green:0.035,blue:0.105)

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing:12) {
                Image(systemName:"person.3.fill").font(.title3)
                Text("Meus grupos").font(.system(.headline,design:.rounded))
                Spacer()
                Image(systemName:"chevron.up").font(.footnote.bold())
            }
            .foregroundStyle(.white).padding(.horizontal,18)
            .frame(maxWidth:.infinity,minHeight:54)
            .background(LinearGradient(colors:[crimson,Color(red:0.58,green:0.01,blue:0.06)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:17,style:.continuous))
        }
        .buttonStyle(.plain)
        .sheet(isPresented:$showing) {
            VStack(spacing:18) {
                HStack {
                    Text("Meus grupos").font(.title2.bold())
                    Spacer()
                    Button { showing = false } label: {
                        Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(.secondary).frame(width:44,height:44)
                    }.accessibilityLabel("Fechar")
                }
                ScrollView {
                    VStack(spacing:12) {
                        if groups.isEmpty {
                            Text("Os convites estarão disponíveis em breve.").foregroundStyle(.secondary).padding(.top,24)
                        }
                        ForEach(groups) { group in
                            Link(destination:group.url) {
                                HStack(spacing:12) {
                                    Image(systemName:group.icon).foregroundStyle(.white).frame(width:40,height:40).background(crimson,in:Circle())
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(group.name).font(.headline).foregroundStyle(.white)
                                        Text(group.url.host ?? "").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName:"arrow.up.right").foregroundStyle(.white)
                                }.padding(14).background(Color(white:0.11),in:RoundedRectangle(cornerRadius:18))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(20).background(Color(white:0.05).ignoresSafeArea())
            .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
    }
}

private struct CatalogSkinIcon: View {
    let photo: RecursosOnlineSync.SkinPhoto?
    let texture: Bool
    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo.jpg) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if texture {
                Image("LoginBrand").resizable().interpolation(.high).scaledToFit()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Image("HSCardIcon").resizable().scaledToFit()
            }
        }.accessibilityHidden(true)
    }
}
