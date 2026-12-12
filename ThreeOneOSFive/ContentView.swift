import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.licenseActiveUsers) private var licenseActiveUsers
    @Environment(\.appLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var patchDraftCoordinator: PatchDraftCoordinator
    @EnvironmentObject private var patchStore: PatchProjectStore
    @EnvironmentObject private var repositoryStore: PackageRepositoryStore
    @AppStorage(FeatureVisibility.developerModeStorageKey)
    private var developerModeEnabled = true
    @State private var tabNavigation: AppTabNavigationState
    @State private var showChat = false
    @State private var showSettings = false
    @State private var showLogs = false

    init() {
#if targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        let initialTab: Int
        if arguments.contains("--simulate-new-tab") {
            initialTab = 1
        } else if arguments.contains("--simulate-sources-tab") {
            initialTab = 2
        } else if arguments.contains("--simulate-installed-tab")
                    || arguments.contains("--simulate-patch-tab")
                    || arguments.contains("--simulate-wallpaper-tab") {
            initialTab = 3
        } else if arguments.contains("--simulate-files-tab") {
            initialTab = 4
        } else if arguments.contains("--simulate-search-tab") {
            initialTab = 5
        } else {
            initialTab = AppSection.installed.rawValue
        }
        _tabNavigation = State(initialValue: AppTabNavigationState(selectedTab: initialTab))
        _showSettings = State(
            initialValue: arguments.contains("--simulate-settings")
        )
#else
        _tabNavigation = State(initialValue: AppTabNavigationState())
#endif
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                regularLayout
            } else {
                compactLayout
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 6) {
                Button { showChat = true } label: {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.red)
                        .padding(.vertical, 3)
                }.buttonStyle(.plain).accessibilityLabel("Abrir chat global")
                Spacer(minLength: 0)
                Image(systemName: "person.2.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.red)
                    .accessibilityHidden(true)
                Text("USUÁRIOS ATIVOS")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.78))
                Text(licenseActiveUsers)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.red)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .accessibilityIdentifier("topActiveUsersCounter")
        }
        .tint(AppTheme.accent)
        .imageScale(.small)
        .onChange(of: developerModeEnabled) { _ in
            tabNavigation.reconcileSelection(with: featureVisibility)
        }
        .onAppear {
            tabNavigation.reconcileSelection(with: featureVisibility)
        }
        .fullScreenCover(isPresented: $showChat) { TeusChatView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showLogs) { LogView() }
        .patchStorePresentation(patchStore)
        .repositoryStorePresentation(repositoryStore, patchStore: patchStore)
    }

    private var compactLayout: some View {
        RoyalDashboardView()
    }

    private var regularLayout: some View {
        RoyalDashboardView()
    }

    @ViewBuilder
    private func sectionContent(_ section: AppSection) -> some View {
        switch section {
        case .home:
            RepositoryHomeView(
                onOpenSettings: openSettings,
                onOpenLogs: openLogs
            )
        case .new:
            RepositoryNewView(
                onOpenSettings: openSettings,
                onOpenLogs: openLogs
            )
        case .sources:
            RepositorySourcesView(
                onOpenSettings: openSettings,
                onOpenLogs: openLogs
            )
        case .installed:
            PatchProjectsView(
                onOpenSettings: openSettings,
                onOpenLogs: openLogs
            )
        case .files:
            AppDataBrowserView(
                tabSession: filesTabSession,
                onOpenSettings: openSettings,
                onOpenLogs: openLogs
            )
        case .search:
            RepositorySearchView(
                onOpenSettings: openSettings,
                onOpenLogs: openLogs
            )
        }
    }

    private var tabSelection: Binding<Int> {
        Binding(
            get: { tabNavigation.selectedTab },
            set: { tabNavigation.select($0) }
        )
    }

    private var filesTabSession: Binding<FilesTabSession> {
        Binding(
            get: { tabNavigation.filesTabs },
            set: { tabNavigation.setFilesTabs($0) }
        )
    }

    private var featureVisibility: FeatureVisibility {
        FeatureVisibility(developerModeEnabled: developerModeActive)
    }

    private var developerModeActive: Bool {
#if targetEnvironment(simulator)
        developerModeEnabled
            || ProcessInfo.processInfo.arguments.contains("--simulate-developer-mode")
            || ProcessInfo.processInfo.arguments.contains("--simulate-files-tab")
#else
        developerModeEnabled
#endif
    }

    private var selectedVisibleSection: AppSection {
        let selected = AppSection(rawValue: tabNavigation.selectedTab)
        return selected.flatMap {
            featureVisibility.isVisible($0) ? $0 : nil
        } ?? .installed
    }

    private func openSettings() {
        showSettings = true
    }

    private func openLogs() {
        showLogs = true
    }
}

private struct CompactTabLabel: View {
    let title: String
    let systemImage: String

    @ViewBuilder
    var body: some View {
        if let image = UIImage(
            systemName: systemImage,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        )?.withRenderingMode(.alwaysTemplate) {
            Image(uiImage: image)
        } else {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
        }
        Text(title)
    }
}

private extension AppSection {
    var titleKey: String {
        switch self {
        case .home: return "tab.home"
        case .new: return "tab.new"
        case .sources: return "tab.sources"
        case .installed: return "tab.installed"
        case .files: return "tab.files"
        case .search: return "tab.search"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .new: return "clock.fill"
        case .sources: return "shippingbox.fill"
        case .installed: return "tray.full.fill"
        case .files: return "folder.fill"
        case .search: return "magnifyingglass"
        }
    }
}


// Custom dashboard presentation. Existing Installed functionality remains available.
private struct RoyalDashboardView: View {
    @Environment(\.licenseExpiry) private var licenseExpiry
    @EnvironmentObject private var patchStore: PatchProjectStore
    @State private var selectedCategory = "FF NORMAL"

    @State private var matchingAssetFiles: [URL] = []
    @State private var bundledHSFiles: [URL] = []
    private func cleanPatchName(_ name: String) -> String {
        if name.lowercased() == "pers dimitri" { return "PERS - DIMITRI" }
        if name.lowercased() == "pers alok22" { return "PERS - ALOK 22" }
        if name.lowercased() == "pers alok2" { return "PERS - ALOK 2" }
        if name.lowercased() == "pers santino-2" { return "PERS - SANTINO" }
        let normalized = name
            .replacingOccurrences(of: "├ç", with: "Ç")
            .replacingOccurrences(of: "PESCOC╠ºO", with: "PESCOÇO")
            .replacingOccurrences(of: "PESCOÇO", with: "PESCOÇO")
            .precomposedStringWithCanonicalMapping
        return normalized
            .replacingOccurrences(
                of: #"(?i)(?:\s*[-–—_/]\s*|\s+)(?:FFTH|FFMAX|MAX)\s*[-–—_]*\s*$"#,
                with: "",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct ListedFile: Identifiable {
        let id: String
        let name: String
    }
    private var listedFiles: [ListedFile] {
        guard bundledImportPrepared else { return [] }
        let assetId = selectedCategory == "FF MAX"
            ? "YJ~2FW7EkU5pRkVg51NrKyx4LXid8~3D"
            : "U6Zffc4YIR3DslNj3cXvYGAqz58~3D"
        // Show .3105 packages, not arbitrary asset files. Classify installed
        // projects by their declared target directory rather than package name.
        // Bundled .3105 files live at the root of BundledPatches, not in
        // Documents/assetindexer.*. Display them immediately in both game tabs.
        // Packages explicitly named FFMAX belong to FF MAX; the others to FF NORMAL.
        let categoryPackages = bundledHSFiles.filter { url in
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()
            if stem == "pers dimitri" || stem == "pers alok22" || stem == "pers alok2" || stem == "pers santino-2" || stem.hasPrefix("optionalab_avatar") { return selectedCategory == "TEXTURA" }
            let isApostado = url.deletingPathExtension().lastPathComponent.hasSuffix(" APOSTADO")
            if isApostado { return selectedCategory == "APOSTADO" }
            let isMax = url.deletingPathExtension().lastPathComponent
                .localizedCaseInsensitiveContains("MAX")
            switch selectedCategory {
            case "FF MAX": return isMax
            case "FF NORMAL": return !isMax
            case "HS VIPS": return false
            default: return false
            }
        }
        // The bundled file is the canonical row. A previously imported copy
        // must not create a second row with a different display name.
        let bundledPackageIDs = Set(bundledHSFiles.compactMap { url -> UUID? in
            guard let data = try? PatchProjectLibrary.readPackage(at: url),
                  let summary = try? PatchPackageCodec.inspect(data) else { return nil }
            return summary.packageID
        })
        let documents = (categoryPackages + matchingAssetFiles).map { url -> ListedFile in
            if let data = try? PatchProjectLibrary.readPackage(at: url),
               let summary = try? PatchPackageCodec.inspect(data),
               let existing = patchStore.items.first(where: { $0.id == summary.packageID && $0.project != nil }) {
                return ListedFile(id: "project-\(existing.id)", name: cleanPatchName(url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: " APOSTADO", with: "")))
            }
            return ListedFile(id: url.path, name: cleanPatchName(url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: " APOSTADO", with: "")))
        }
        let installed = patchStore.items.compactMap { item -> ListedFile? in
            guard let project = item.project, item.canInspectContents,
                  !bundledPackageIDs.contains(item.id) else { return nil }
            let paths = project.rules.map(\.relativePath) + project.directories.map(\.relativePath)
            guard paths.contains(where: { path in
                if selectedCategory == "TEXTURA" { return path.split(separator: "/").contains { $0.lowercased().hasPrefix("optionalab_avatar") } }
                if selectedCategory == "APOSTADO" { return ("/" + path.lowercased() + "/").contains("/documents/contentcache/compulsory/ios/gameassetbundles/cache_res.gkllyqzsx4attde55sdmrh9sjoi~3d/") }
                return path.split(separator: "/").contains(where: { component in
                    String(component).lowercased() == "assetindexer.\(assetId.lowercased())"
                })
            }) else { return nil }
            return ListedFile(id: "project-\(item.id)", name: cleanPatchName(project.name))
        }
        // De-duplicate by stable project ID, then by normalized visible name.
        // Keep the bundled copy first to preserve its friendly display name.
        var seenIDs = Set<String>()
        var seenNames = Set<String>()
        return (documents + installed).filter { file in
            let nameKey = file.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
            return seenIDs.insert(file.id).inserted && seenNames.insert(nameKey).inserted
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    // The checked state is derived from a real, restorable transaction,
    // rather than from an in-memory selection that survives failed restores.
    @State private var selectedAssetPath: String? = nil
    @State private var activationBusy = false
    @State private var pendingActivationPackageID: UUID? = nil
    @State private var bundledImportQueue: [URL] = []
    @State private var bundledImportInProgress = false
    @State private var bundledImportPrepared = false
    @State private var activationMessage: String? = nil
    @State private var showActivationMessage = false
    @State private var showSupport = false
    private let red = Color(red: 1, green: 0, blue: 0)
    private let panel = Color.clear
    private let outline = Color(red: 0.26, green: 0.035, blue: 0.055)
    private let categories: [(String, String)] = [
        ("FF NORMAL", "crown.fill"), ("FF MAX", "crown.fill"),
        // ("APOSTADO", "bolt.fill"), // Temporariamente ocultada
        ("TEXTURA", "gearshape.fill")
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    statusPanel
                    categoryPanel

                }
                .padding(.horizontal, 18)
                .padding(.top, 20)
            }

        }
        .preferredColorScheme(.dark)
        .onAppear { prepareBundledImports() }
        .onChange(of: patchStore.isBusy) { busy in
            if !busy && bundledImportInProgress {
                bundledImportInProgress = false
                patchStore.reload()
                importNextBundledPackage()
                return
            }
            // The store loads asynchronously on launch. Resume the bundled
            // import queue when that initial load (or another task) completes.
            if !busy && !bundledImportQueue.isEmpty {
                importNextBundledPackage()
                return
            }
            guard !busy, let packageID = pendingActivationPackageID else { return }
            pendingActivationPackageID = nil
            patchStore.reload()
            guard let imported = patchStore.items.first(where: { $0.id == packageID && $0.project != nil }) else {
                activationBusy = false
                activationMessage = "Não foi possível importar este arquivo .3105. Confira o erro apresentado pela biblioteca de patches."
                showActivationMessage = true
                return
            }
            activateListedFile(ListedFile(id: "project-\(imported.id)", name: imported.project?.name ?? "Patch"))
        }
        .alert(activationMessage == "HS ATIVADO COM SUCESSO" || activationMessage == "HS DESATIVADO COM SUCESSO" ? "FEITO" : "Ativação do arquivo", isPresented: $showActivationMessage) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(activationMessage ?? "Não foi possível concluir a operação.")
        }
        .alert("Suporte", isPresented: $showSupport) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("As informações de suporte não estão configuradas neste projeto.")
        }
    }


    private var iphoneModelName: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = systemInfo.machine
        let identifier = withUnsafeBytes(of: machine) { bytes in
            let chars = bytes.bindMemory(to: CChar.self)
            return String(cString: chars.baseAddress!)
        }
        let models: [String: String] = [
            "iPhone10,1": "iPhone 8", "iPhone10,4": "iPhone 8",
            "iPhone10,2": "iPhone 8 Plus", "iPhone10,5": "iPhone 8 Plus",
            "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2ª geração)",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,6": "iPhone SE (3ª geração)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
            "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
            "i386": "iPhone (simulador)", "x86_64": "iPhone (simulador)", "arm64": "iPhone (simulador)"
        ]
        return models[identifier] ?? identifier
    }

    private var dispositivoSuportado: Bool {
        let version = AppInfo.versionTuple
        return ExploitSupportPolicy.isSupported(
            major: version.major,
            minor: version.minor,
            patch: version.patch,
            build: AppInfo.osBuild
        )
    }

    private var statusPanel: some View {
        VStack(spacing: 18) {
            HStack {
                Text("STATUS DO DISPOSITIVO").font(.system(size: 17, weight: .bold, design: .rounded)).tracking(2)
                    .foregroundStyle(.white)
                Spacer()
                Circle().fill(red).frame(width: 9, height: 9)
            }
            statusRow("iphone.gen3", "Device", iphoneModelName, red)
            Button { showSupport = true } label: {
                statusRow("checkmark.seal.fill", "Suporte", dispositivoSuportado ? "SUPORTADO" : "NÃO SUPORTADO", dispositivoSuportado ? .green : .red)
            }.buttonStyle(.plain)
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
                    Button { selectedCategory = item.0; if item.0 == "FF NORMAL" || item.0 == "FF MAX" || item.0 == "APOSTADO" || item.0 == "TEXTURA" { refreshAssetFiles() } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.1).font(.system(size: 13, weight: .bold))
                            Text(item.0).font(.system(size: 12, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(selectedCategory == item.0 ? Color.white : Color.gray)
                        .padding(.horizontal, 6)
                        .frame(height: 46)
                        .padding(.horizontal, item.0 == "APOSTADO" ? 8 : 10)
                        .background(selectedCategory == item.0 ? Color(red: 1, green: 0, blue: 0) : Color(white: 0.06), in: Capsule())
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
            if selectedCategory == "FF NORMAL" || selectedCategory == "FF MAX" || selectedCategory == "APOSTADO" || selectedCategory == "TEXTURA" {
                if listedFiles.isEmpty {
                    Text("Nenhum arquivo .3105 disponível para \(selectedCategory).")
                        .foregroundStyle(Color(white: 0.72)).font(.system(size: 13))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.vertical, 36)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(listedFiles) { file in
                            Button {
                                activateListedFile(file)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(selectedCategory == "TEXTURA" ? (["PERS - DIMITRI": "DimitriSkin", "PERS - ALOK 22": "Alok22Skin", "PERS - ALOK 2": "AlokSkin", "PERS - SANTINO": "SantinoSkin"][file.name] ?? "HSCardIcon") : "HSCardIcon")
                                        .resizable()
                                        .scaledToFit()
                                        .padding(2)
                                        .frame(width: selectedCategory == "TEXTURA" ? 64 : 47, height: selectedCategory == "TEXTURA" ? 80 : 47)
                                        .background(Color.black, in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(outline.opacity(selectedCategory == "TEXTURA" ? 0 : 0.8), lineWidth: 1))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(file.name == "PERS - ALOK 22" ? "PERS - ALOK 2" : file.name)
                                            .font(.system(size: 14, weight: .black, design: .rounded))
                                            .tracking(0.3)
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.8)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(selectedCategory == "TEXTURA" ? "SKIN / TEXTURAS" : selectedCategory)
                                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                                            .tracking(2)
                                            .foregroundStyle(red)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: isListedFileActive(file) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 27, weight: .medium))
                                        .foregroundStyle(isListedFileActive(file) ? red : Color(white: 0.21))
                                        .fixedSize()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: selectedCategory == "TEXTURA" ? 100 : 82, alignment: .center)
                                .background(Color.black, in: RoundedRectangle(cornerRadius: 20))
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
                                            .shadow(color: .red.opacity(0.15), radius: 1.5)
                                    }
                                    .allowsHitTesting(false)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(activationBusy)
                        }
                    }
                }
            } else {
                Text("Nenhum patch nesta categoria.")
                    .foregroundStyle(Color(white: 0.72)).font(.system(size: 15))
                    .frame(maxWidth: .infinity).padding(.vertical, 36)
            }

        }
        .padding(20)
        .background(panel, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(outline, lineWidth: 1.2))
        .onAppear { refreshAssetFiles() }
    }

    // Load the HS VIPS files shipped inside the app into the patch library.
    // They are imported only when not already present; activation remains a
    // separate user action and only reports success after a real apply.
    private func prepareBundledImports() {
        guard !bundledImportPrepared else { return }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("BundledPatches", isDirectory: true),
              let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        bundledImportPrepared = true
        // Display bundled files immediately, even if their import or validation fails.
        bundledHSFiles = urls.filter { $0.pathExtension.lowercased() == "3105" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        bundledImportQueue = urls.filter { url in
            guard url.pathExtension.lowercased() == "3105",
                  let data = try? PatchProjectLibrary.readPackage(at: url),
                  let summary = try? PatchPackageCodec.inspect(data) else { return false }
            return !patchStore.items.contains(where: { $0.id == summary.packageID })
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        importNextBundledPackage()
    }

    private func importNextBundledPackage() {
        guard !patchStore.isBusy, !bundledImportInProgress else { return }
        while !bundledImportQueue.isEmpty {
            let url = bundledImportQueue.removeFirst()
            guard let data = try? PatchProjectLibrary.readPackage(at: url),
                  let summary = try? PatchPackageCodec.inspect(data),
                  !patchStore.items.contains(where: { $0.id == summary.packageID }) else { continue }
            bundledImportInProgress = true
            patchStore.importPackage(at: url)
            return
        }
    }

    private func packageID(for file: ListedFile) -> UUID? {
        if file.id.hasPrefix("project-") {
            return UUID(uuidString: String(file.id.dropFirst("project-".count)))
        }
        guard let data = try? PatchProjectLibrary.readPackage(at: URL(fileURLWithPath: file.id)),
              let summary = try? PatchPackageCodec.inspect(data) else { return nil }
        return summary.packageID
    }

    private func isListedFileActive(_ file: ListedFile) -> Bool {
        guard let id = packageID(for: file) else { return false }
        return DevicePatchService.latestReceipt(projectID: id) != nil
    }

    private func deactivateListedFile(_ file: ListedFile, receipt: PatchTransactionReceipt) {
        activationBusy = true
        Task.detached(priority: .userInitiated) {
            do {
                try DevicePatchService.restore(receipt: receipt)
                await MainActor.run {
                    selectedAssetPath = nil
                    activationBusy = false
                    patchStore.reload()
                    activationMessage = "HS DESATIVADO COM SUCESSO"
                    showActivationMessage = true
                }
            } catch {
                await MainActor.run {
                    activationBusy = false
                    activationMessage = "Não foi possível desativar o arquivo: \(error.localizedDescription). O arquivo permanece marcado como ativo enquanto a restauração não for concluída."
                    showActivationMessage = true
                }
            }
        }
    }

    private func activateListedFile(_ file: ListedFile) {
        guard !activationBusy else { return }
        if let id = packageID(for: file),
           let receipt = DevicePatchService.latestReceipt(projectID: id) {
            deactivateListedFile(file, receipt: receipt)
            return
        }
        // Import bundled and document packages through the same validated library
        // pipeline used by the regular file importer. Never treat an unvalidated
        // resource as an executable patch.
        if !file.id.hasPrefix("project-") {
            let sourceURL = URL(fileURLWithPath: file.id)
            guard sourceURL.pathExtension.lowercased() == "3105",
                  FileManager.default.fileExists(atPath: sourceURL.path) else {
                activationMessage = "Arquivo .3105 não encontrado."
                showActivationMessage = true
                return
            }
            guard !patchStore.isBusy else {
                activationMessage = "Aguarde a conclusão da operação anterior."
                showActivationMessage = true
                return
            }
            do {
                let packageData = try PatchProjectLibrary.readPackage(at: sourceURL)
                let summary = try PatchPackageCodec.inspect(packageData)
                pendingActivationPackageID = summary.packageID
                activationBusy = true
                patchStore.importPackage(at: sourceURL)
            } catch {
                activationMessage = "Arquivo inválido ou não suportado: \(error.localizedDescription)"
                showActivationMessage = true
            }
            return
        }
        guard let item = patchStore.items.first(where: { "project-\($0.id)" == file.id }),
              let baseProject = item.project else {
            activationMessage = "O patch ainda não está disponível na biblioteca."
            showActivationMessage = true
            return
        }
        activationBusy = true
        Task.detached(priority: .userInitiated) {
            do {
                let project = item.summary.schemaVersion >= 2 && item.canInspectContents
                    ? try PatchProjectLibrary.synchronizeWorkspace(item: item)
                    : baseProject
                _ = try DevicePatchService.apply(project: project)
                await MainActor.run {
                    selectedAssetPath = file.id
                    activationBusy = false
                    patchStore.reload()
                    activationMessage = "HS ATIVADO COM SUCESSO"
                    showActivationMessage = true
                }
            } catch {
                await MainActor.run {
                    activationBusy = false
                    activationMessage = "Não foi possível aplicar o patch: \(error.localizedDescription)"
                    showActivationMessage = true
                }
            }
        }
    }

    // Match parent directory components, never the filename. Limited to app-accessible Documents.
    private func refreshAssetFiles() {
        let assetId = selectedCategory == "FF MAX"
            ? "YJ~2FW7EkU5pRkVg51NrKyx4LXid8~3D"
            : "U6Zffc4YIR3DslNj3cXvYGAqz58~3D"
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let enumerator = FileManager.default.enumerator(at: documents,
                  includingPropertiesForKeys: [.isRegularFileKey],
                  options: [.skipsHiddenFiles]) else {
            matchingAssetFiles = []
            return
        }
        var found: [URL] = []
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "3105",
                  (selectedCategory == "TEXTURA" ? url.lastPathComponent.lowercased().hasPrefix("optionalab_avatar") : selectedCategory == "APOSTADO" ? (url.deletingLastPathComponent().path.lowercased() + "/").contains("/documents/contentcache/compulsory/ios/gameassetbundles/cache_res.gkllyqzsx4attde55sdmrh9sjoi~3d/") : url.deletingLastPathComponent().pathComponents.contains(where: { component in
                      let name = component.lowercased()
                      return name == "assetindexer.\(assetId.lowercased())"
                  })),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            found.append(url)
            if found.count >= 200 { break }
        }
        matchingAssetFiles = Array(Set(found)).sorted { $0.lastPathComponent < $1.lastPathComponent }

    }

    private func heading(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold))
                .foregroundStyle(red).frame(width: 55, height: 55)
                .background(red.opacity(0.12), in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(outline))
            Text(title).font(.custom("Montserrat-Bold", size: 18))
                .tracking(2).foregroundStyle(.white).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Circle().fill(red).frame(width: 8, height: 8)
        }
    }
}

private enum SharedLEDClock {
    static func phase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.0) / 3.0
    }
}


// Chat UI — independent of the app's other tools.
import SwiftUI
import Foundation
import UIKit

private struct TCProfile: Decodable { let id: String; let name: String }
private struct TCSession: Decodable { let token: String; let expires: Double; let me: TCProfile? }
private struct TCMessage: Decodable, Identifiable {
    let id: Int; let author: String; let name: String; let body: String; let created: Double; let is_admin: Int; let mine: Bool
}
private struct TCSnapshot: Decodable { let messages: [TCMessage]; let pin: String; let online: Int; let me: TCProfile? }
private struct TCOk: Decodable { let ok: Bool }
private struct TCFailure: Decodable { let error: String }
private struct TCError: LocalizedError { let message: String; var errorDescription: String? { message } }

@MainActor private final class TCModel: ObservableObject {
    // Update this URL if your Cloudflare workers.dev subdomain differs.
    private let base = URL(string: "https://teus7x-chat.teus7x.workers.dev")!
    @Published var messages: [TCMessage] = []
    @Published var pin = ""
    @Published var online = 0
    @Published var profile: TCProfile?
    @Published var connected = false
    @Published var busy = false
    @Published var sending = false
    @Published var error = ""
    @Published var ready = false
    private var token = ""
    private var expiry: Double = 0
    private var socket: URLSessionWebSocketTask?
    private var listener: Task<Void, Never>?
    private var refreshBusy = false
    private var stopped = false
    private var credentials: [String:String] = [:]

    private func request<T: Decodable>(_ path: String, data: [String:String]? = nil, authenticated: Bool = true) async throws -> T {
        var req = URLRequest(url: base.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        if authenticated { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let data { req.httpMethod = "POST"; req.setValue("application/json", forHTTPHeaderField: "Content-Type"); req.httpBody = try JSONEncoder().encode(data) }
        let (bytes, res) = try await URLSession.shared.data(for: req)
        guard let http = res as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw TCError(message: (try? JSONDecoder().decode(TCFailure.self, from: bytes).error) ?? "Não foi possível conectar ao chat.")
        }
        return try JSONDecoder().decode(T.self, from: bytes)
    }
    private func authenticate() async throws {
        let s: TCSession = try await request("session", data: credentials, authenticated: false)
        token = s.token; expiry = s.expires; profile = s.me; ready = true
    }
    func run(key: String, device: String) async {
        stopped = false; credentials = ["key":key,"device":device]; busy = true; error = ""
        defer { stop(); busy = false }
        guard !key.isEmpty, !device.isEmpty else { error = "Entre com uma Key válida antes de abrir o chat."; return }
        while !Task.isCancelled && !stopped {
            do {
                if token.isEmpty || expiry - Date().timeIntervalSince1970 * 1000 < 60000 {
                    disconnect(); try await authenticate()
                }
                busy = false
                if profile != nil { if socket == nil { connect() }; try await refresh() }
                try await Task.sleep(nanoseconds: 25_000_000_000)
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription; busy = false; connected = false; disconnect(); token = ""; try? await Task.sleep(nanoseconds: 10_000_000_000) }
        }
    }
    func refresh() async throws {
        guard !refreshBusy, !stopped else { return }
        refreshBusy = true; defer { refreshBusy = false }
        let s: TCSnapshot = try await request("state")
        guard !stopped else { return }
        messages = s.messages; pin = s.pin; online = s.online; profile = s.me; error = ""
    }
    func saveName(_ name: String) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do { let _: TCOk = try await request("profile",data:["name":name]); try await authenticate(); disconnect(); connect(); try await refresh() }
        catch { self.error = error.localizedDescription }
    }
    func send(_ text: String) async -> Bool {
        guard !sending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        sending = true; defer { sending = false }
        do { let _: TCOk = try await request("send",data:["text":text]); try? await refresh(); return true }
        catch { self.error = error.localizedDescription; return false }
    }
    private func connect() {
        guard !stopped, profile != nil, socket == nil else { return }
        var parts = URLComponents(url: base.appendingPathComponent("ws"), resolvingAgainstBaseURL: false)!
        parts.scheme = "wss"
        guard let url = parts.url else { return }
        var req = URLRequest(url: url); req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let ws = URLSession.shared.webSocketTask(with: req); socket = ws; ws.resume()
        listener = Task { [weak self] in
            while !Task.isCancelled {
                do { _ = try await ws.receive(); guard let self, self.socket === ws, !self.stopped else { return }; self.connected = true; try await self.refresh() }
                catch { guard let self, self.socket === ws else { return }; self.socket = nil; self.connected = false; return }
            }
        }
    }
    private func disconnect() { listener?.cancel(); listener = nil; socket?.cancel(with: .goingAway, reason: nil); socket = nil; connected = false }
    func stop() { stopped = true; disconnect(); token = ""; credentials = [:]; ready = false }
}

struct TeusChatView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("license.savedKey") private var savedKey = ""
    @StateObject private var model = TCModel()
    @State private var draft = ""
    @State private var name = ""
    @State private var showProfile = false
    @State private var showEmoji = false
    @State private var useLight = false
    private let accent = Color(red: 0.95, green: 0.08, blue: 0.15)
    private var canvas: Color { useLight ? Color(white: 0.94) : Color(red:0.055,green:0.045,blue:0.05) }
    private var bubble: Color { useLight ? .white : Color(red:0.15,green:0.105,blue:0.115) }
    private var ink: Color { useLight ? .black : .white }
    private var header: some View {
        HStack(spacing: 11) {
            Button { dismiss() } label: { Image(systemName:"chevron.left").font(.system(size:20,weight:.bold)).frame(width:36,height:44) }
            Image("LoginBrand").resizable().scaledToFill().frame(width:42,height:42).clipShape(Circle())
            VStack(alignment:.leading,spacing:3) {
                Text("TROPA TEUS7X").font(.system(size:18,weight:.heavy,design:.rounded)).lineLimit(1)
                HStack(spacing:5) { Circle().fill(model.connected ? Color.green : Color.gray).frame(width:7,height:7); Text("\(model.online) online").font(.caption).lineLimit(1) }
            }
            Spacer(minLength:4)
            Button { useLight.toggle() } label: { Image(systemName:useLight ? "moon.fill":"sun.max.fill").font(.system(size:21)) }.accessibilityLabel("Alternar tema")
            Button { name = model.profile?.name ?? ""; showProfile = true } label: { Image(systemName:"person.crop.circle").font(.system(size:23)) }.accessibilityLabel("Meu perfil")
        }.foregroundStyle(.white).padding(.horizontal,12).padding(.vertical,10).background(Color(red:0.35,green:0.025,blue:0.045))
    }
    var body: some View {
        VStack(spacing:0) {
            header
            if !model.pin.isEmpty { HStack(alignment:.top,spacing:9) { Image(systemName:"pin.fill").foregroundStyle(accent); Text(model.pin).font(.system(size:13,weight:.semibold)).foregroundStyle(ink).frame(maxWidth:.infinity,alignment:.leading) }.padding(12).background(bubble) }
            if !model.error.isEmpty { Text(model.error).font(.caption).foregroundStyle(accent).padding(8).frame(maxWidth:.infinity) }
            if model.profile == nil {
                Spacer()
                if model.ready { VStack(spacing:14) { Image(systemName:"person.crop.circle.badge.plus").font(.system(size:46)).foregroundStyle(accent); Text("Escolha seu nome").font(.title2.bold()).foregroundStyle(ink); TextField("Seu apelido",text:$name).textFieldStyle(.roundedBorder).autocorrectionDisabled(); Button("Entrar no chat") { Task { await model.saveName(name) } }.buttonStyle(.borderedProminent).tint(accent).disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).count < 2 || model.busy) }.padding(28) }
                else { ProgressView().tint(accent); Text("Conectando ao chat…").foregroundStyle(ink).font(.caption).padding(10) }
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView { LazyVStack(spacing:8) { ForEach(model.messages) { item in messageRow(item).id(item.id) }; Color.clear.frame(height:1).id("chat-bottom") }.padding(.horizontal,12).padding(.vertical,10) }
                        .background { GeometryReader { g in ZStack { canvas; ForEach(0..<30,id:\.self) { i in Image(systemName:["heart.fill","star.fill","bolt.fill","bubble.left.fill","paperplane.fill"][i % 5]).font(.system(size:16)).foregroundStyle(ink.opacity(0.035)).position(x: CGFloat((i*79)%max(1,Int(g.size.width))),y:CGFloat((i*113)%max(1,Int(g.size.height)))) } } } }
                        .onAppear { proxy.scrollTo("chat-bottom",anchor:.bottom) }
                        .onChange(of:model.messages.last?.id) { _ in withAnimation(.easeOut(duration:0.18)) { proxy.scrollTo("chat-bottom",anchor:.bottom) } }
                }
                if showEmoji { HStack { ForEach(["😀","😂","🔥","❤️","👍","😎","🙌"],id:\.self) { emoji in Button(emoji) { draft += emoji; showEmoji = false }.font(.title2) } }.padding(8).frame(maxWidth:.infinity).background(bubble) }
                HStack(spacing:10) {
                    Button { showEmoji.toggle() } label: { Image(systemName:"plus").font(.system(size:25,weight:.medium)).foregroundStyle(accent) }.accessibilityLabel("Emojis")
                    TextField("Mensagem",text:$draft,axis:.vertical).lineLimit(1...4).padding(12).foregroundStyle(ink).background(bubble,in:RoundedRectangle(cornerRadius:24))
                    Button { let text = draft; Task { if await model.send(text), draft == text { draft = "" } } } label: { Image(systemName:"paperplane.fill").font(.system(size:20,weight:.semibold)).foregroundStyle(.white).frame(width:46,height:46).background(accent,in:Circle()) }.disabled(model.sending || draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).opacity(draft.isEmpty ? 0.65 : 1).accessibilityLabel("Enviar mensagem")
                }.padding(.horizontal,12).padding(.vertical,9).background(canvas)
            }
        }.background(canvas.ignoresSafeArea()).preferredColorScheme(useLight ? .light:.dark)
            .task { await model.run(key:savedKey,device:UIDevice.current.identifierForVendor?.uuidString ?? "") }
            .onDisappear { model.stop() }
            .alert("Meu perfil",isPresented:$showProfile) { TextField("Apelido",text:$name); Button("Salvar") { Task { await model.saveName(name) } }; Button("Cancelar",role:.cancel){} } message: { Text("Seu nome será visível para os participantes.") }
    }
    private func messageRow(_ m:TCMessage) -> some View {
        let palette:[Color] = [.cyan,.pink,.purple,.green,.orange,.blue]
        let index = m.author.utf8.reduce(0) { ($0+Int($1)) % 6 }
        let color = m.is_admin == 1 ? accent : palette[index]
        return HStack(alignment:.bottom,spacing:8) {
            if m.mine { Spacer(minLength:42) } else { Text(String(m.name.prefix(1)).uppercased()).font(.system(size:14,weight:.bold)).foregroundStyle(.white).frame(width:33,height:33).background(color.opacity(0.8),in:Circle()) }
            VStack(alignment:.leading,spacing:4) {
                if !m.mine { HStack(spacing:4) { Text(m.name).font(.system(size:13,weight:.bold)).foregroundStyle(color); if m.is_admin == 1 { Image(systemName:"checkmark.seal.fill").font(.caption).foregroundStyle(accent) } } }
                Text(m.body).font(.system(size:16)).foregroundStyle(m.mine ? .white:ink).textSelection(.enabled)
                HStack(spacing:4) { Spacer(minLength:8); Text(Date(timeIntervalSince1970:m.created/1000),style:.time).font(.system(size:10)).foregroundStyle(m.mine ? .white.opacity(0.65):.gray); if m.mine { Image(systemName:"checkmark").font(.system(size:10)).foregroundStyle(.white.opacity(0.65)).accessibilityLabel("Enviada") } }
            }.padding(.horizontal,12).padding(.vertical,8).frame(maxWidth:260,alignment:.leading).fixedSize(horizontal:false,vertical:true).background(m.mine ? Color(red:0.4,green:0.035,blue:0.065):bubble,in:RoundedRectangle(cornerRadius:14))
            if !m.mine { Spacer(minLength:35) }
        }
    }
}
