import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.licenseActiveUsers) private var licenseActiveUsers
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var patchStore: PatchProjectStore
    @EnvironmentObject private var repositoryStore: PackageRepositoryStore
    @State private var showSettings = false
    @State private var showLogs = false
    @State private var showAppGroupAlert = false
    @StateObject private var scanCoordinator = ScanCoordinator()

    var body: some View {
        Group {
            CallProtectedDashboard()
        }
        .overlay(alignment: .top) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                TeusActiveUsersBadge(count: licenseActiveUsers)
                .accessibilityIdentifier("topActiveUsersCounter")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(Color.clear)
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

}


// MARK: - ChatGPT-style entry screen shown before the license gate
struct ChatGPTHomeView: View {
    let onSubmit: (String) -> Void
    @State private var selectedTab = 0
    @State private var draft = ""
    private struct AIMessage: Codable { let role: String; let content: String }
    private struct AIRequest: Encodable { let messages: [AIMessage] }
    private struct AIResponse: Decodable { let response: String }
    @State private var sentMessages: [AIMessage] = []
    @State private var loading = false
    @State private var chatError = ""
    @State private var generation = UUID()
    @State private var requestTask: Task<Void, Never>?
    private let endpoint = "https://chat-ai.teus7x.workers.dev"
    @State private var showMenu = false
    @State private var showAttachmentOptions = false
    @FocusState private var inputFocused: Bool

    private let background = Color(red: 0.0, green: 0.0, blue: 0.0)
    private let panel = Color(red: 0.105, green: 0.105, blue: 0.105)
    private let suggestions: [(String, String, String)] = [
        ("folder", "Explorar arquivos", "Encontre arquivos e pastas"),
        ("square.grid.2x2", "Organizar projetos", "Acesse seus projetos"),
        ("paintpalette", "Personalizar", "Ajuste a interface"),
        ("questionmark.circle", "Ajuda e suporte", "Veja opções de ajuda")
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if selectedTab == 0 { chatContent }
                else if selectedTab == 1 { exploreContent }
                else { libraryContent }
            }
            bottomBar
        }
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .confirmationDialog("Adicionar", isPresented: $showAttachmentOptions, titleVisibility: .visible) {
            Button("Enviar imagem") { draft = "Analise esta imagem: "; inputFocused = true }
            Button("Enviar arquivo") { draft = "Quero analisar um arquivo: "; inputFocused = true }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Menu", isPresented: $showMenu, titleVisibility: .visible) {
            Button("Nova conversa") { newChat() }
            Button("Explorar") { selectedTab = 1 }
            Button("Biblioteca") { selectedTab = 2 }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            Button { showMenu = true } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 21, weight: .medium))
                    .frame(width: 42, height: 42)
            }.accessibilityLabel("Abrir menu")
            Spacer()
            Text(selectedTab == 0 ? "ChatGPT" : selectedTab == 1 ? "Explorar" : "Biblioteca")
                .font(.system(size: 17, weight: .semibold))
            Spacer()
            Button { newChat() } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 20, weight: .medium))
                    .frame(width: 42, height: 42)
            }.accessibilityLabel("Nova conversa")
        }
        .foregroundStyle(.white).padding(.horizontal, 14).padding(.top, 5).padding(.bottom, 8)
    }

    private var chatContent: some View {
        VStack(spacing: 0) {
            if sentMessages.isEmpty {
                Spacer()
                VStack(spacing: 18) {
                    Image(systemName: "sparkle").font(.system(size: 42, weight: .regular)).foregroundStyle(.white)
                    Text("Como posso ajudar?").font(.system(size: 27, weight: .semibold)).foregroundStyle(.white)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .trailing, spacing: 14) {
                        ForEach(Array(sentMessages.enumerated()), id: \.offset) { item in
                            Text(item.element.content).font(.system(size: 16)).foregroundStyle(.white)
                                .padding(.horizontal, 16).padding(.vertical, 11)
                                .background(panel, in: RoundedRectangle(cornerRadius: 20))
                                .frame(maxWidth: .infinity, alignment: item.element.role == "user" ? .trailing : .leading)
                        }
                    }.padding(16)
                }
            }
            if loading { ProgressView("Gerando resposta…").padding(8) }
            if !chatError.isEmpty { Text(chatError).font(.caption).foregroundStyle(.red).padding(8) }
            composer
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
        }
    }

    private var exploreContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Explore suas opções").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                ForEach(suggestions, id: \.0) { item in
                    Button {
                        selectedTab = 0
                        draft = "\(item.1): "
                        inputFocused = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: item.0).font(.system(size: 21)).frame(width: 34)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.1).font(.system(size: 16, weight: .semibold))
                                Text(item.2).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
                        }.foregroundStyle(.white).padding(16).background(panel, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 18)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var libraryContent: some View {
        Group {
            if sentMessages.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "books.vertical").font(.system(size: 38)).foregroundStyle(.white.opacity(0.8))
                    Text("Sua biblioteca está vazia").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    Text("As mensagens enviadas nesta sessão aparecerão aqui.").font(.system(size: 14)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
                    Spacer()
                }.padding(24)
            } else {
                List {
                    ForEach(Array(sentMessages.enumerated()), id: \.offset) { item in
                        Text(item.element.content).foregroundStyle(.white).listRowBackground(background)
                    }
                }.scrollContentBackground(.hidden)
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 7) {
            Button { showAttachmentOptions = true } label: {
                Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 30, height: 34)
            }.accessibilityLabel("Adicionar conteúdo")
            TextField("Pergunte alguma coisa", text: $draft, axis: .vertical)
                .font(.system(size: 14)).foregroundStyle(.white).tint(.white)
                .lineLimit(1...3).focused($inputFocused).submitLabel(.send).onSubmit(send)
                .accessibilityIdentifier("homeCommandField")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 32, height: 32).background(.white, in: Circle())
            }.disabled(loading || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                .accessibilityLabel("Enviar mensagem")
        }
        .padding(.leading, 10).padding(.trailing, 7).padding(.vertical, 5)
        .frame(minHeight: 44)
        .background(Color(red: 0.13, green: 0.13, blue: 0.13), in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1) }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton("Chat", icon: "bubble.left.and.bubble.right.fill", index: 0)
            tabButton("Explorar", icon: "safari", index: 1)
            tabButton("Biblioteca", icon: "books.vertical", index: 2)
        }
        .padding(.top, 9).padding(.bottom, 5)
        .background(Color.black.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private func tabButton(_ title: String, icon: String, index: Int) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.16)) { selectedTab = index }; inputFocused = false } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 19, weight: selectedTab == index ? .semibold : .regular))
                Text(title).font(.system(size: 11, weight: selectedTab == index ? .semibold : .regular))
            }.foregroundStyle(selectedTab == index ? .white : .white.opacity(0.48))
                .frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @StateObject private var chatCalls = PhoneCallMonitor()

    private func send() {
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !loading else { return }
        if message.caseInsensitiveCompare("external") == .orderedSame {
            chatCalls.refresh()
            guard !chatCalls.blocked else {
                draft = ""
                return
            }
            onSubmit(message)
        }
        else {
            guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil else {
                chatError = "URL da IA inválida."; return
            }
            guard message.count <= 8000 else { chatError = "Mensagem muito longa."; return }
            sentMessages.append(AIMessage(role: "user", content: message))
            chatError = ""; loading = true
            let current = generation
            let history = Array(sentMessages.suffix(20))
            requestTask = Task { @MainActor in
                defer { if generation == current { loading = false } }
                do {
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 90
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONEncoder().encode(AIRequest(messages: history))
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard generation == current, !Task.isCancelled else { return }
                    if (response as? HTTPURLResponse)?.statusCode == 429 { chatError = "Limite de mensagens atingido. Aguarde um minuto."; return }
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        chatError = "Falha no Worker (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))."; return
                    }
                    let answer = try JSONDecoder().decode(AIResponse.self, from: data)
                    sentMessages.append(AIMessage(role: "assistant", content: answer.response))
                } catch {
                    if generation == current && !Task.isCancelled { chatError = "Não foi possível obter resposta. Verifique a conexão." }
                }
            }
        }
        draft = ""; inputFocused = false
    }

    private func newChat() {
        requestTask?.cancel(); generation = UUID(); loading = false; chatError = ""
        sentMessages.removeAll(); draft = ""; selectedTab = 0; inputFocused = false
    }
}

import CallKit

@MainActor
private final class PhoneCallMonitor: NSObject, ObservableObject, CXCallObserverDelegate {
    @Published private(set) var blocked = true
    private let observer = CXCallObserver()

    override init() {
        super.init()
        observer.setDelegate(self, queue: .main)
        refresh()
    }

    func refresh() {
        blocked = observer.calls.contains { !$0.hasEnded }
    }

    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        Task { @MainActor [weak self] in self?.refresh() }
    }
}

@MainActor
private struct CallProtectedDashboard: View {
    @StateObject private var monitor = PhoneCallMonitor()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if monitor.blocked {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "phone.fill").font(.largeTitle).foregroundColor(.red)
                        Text("Ligação em andamento").font(.title2.bold())
                        Text("O injetor ficará disponível quando a ligação terminar.")
                            .foregroundColor(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .padding(28)
                }
                .preferredColorScheme(.dark)
            } else {
                RoyalDashboardView()
            }
        }
        .onAppear { monitor.refresh() }
        .onChange(of: phase) { state in
            if state == .active { monitor.refresh() }
        }
    }
}

