import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PatchProject: Identifiable, Codable {
    var id = UUID()
    var name: String
    var files: [String] = []
}

@MainActor final class PatchProjectStore: ObservableObject {
    @Published var projects: [PatchProject] = [] { didSet { persist() } }
    private let key = "external.local.projects"
    init() {
        if let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode([PatchProject].self, from: data) { projects = saved }
    }
    private func persist() { if let data = try? JSONEncoder().encode(projects) { UserDefaults.standard.set(data, forKey: key) } }
    func add(_ name: String) { projects.append(PatchProject(name: name)) }
}

@main @MainActor struct ThreeOneOSFiveApp: App {
    @StateObject private var store = PatchProjectStore()
    var body: some Scene { WindowGroup { ContentView().environmentObject(store).preferredColorScheme(.dark) } }
}

struct ContentView: View {
    var body: some View {
        TabView {
            PatchProjectsView().tabItem { Label("Projetos", systemImage: "folder") }
            SettingsView().tabItem { Label("Configurações", systemImage: "gearshape") }
        }.tint(.red)
    }
}

struct PatchProjectsView: View {
    @EnvironmentObject var store: PatchProjectStore
    @State private var name = ""
    @State private var adding = false
    var body: some View {
        NavigationStack {
            List {
                Section("Projetos") {
                    ForEach($store.projects) { $project in
                        NavigationLink { PatchProjectEditorView(project: $project) } label: { Label(project.name, systemImage: "folder.fill") }
                    }.onDelete { store.projects.remove(atOffsets: $0) }
                }
            }.navigationTitle("EXTERNAL")
                .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
                .alert("Nome do projeto", isPresented: $adding) {
                    TextField("Nome", text: $name)
                    Button("Cancelar", role: .cancel) { name = "" }
                    Button("Criar") { let clean = name.trimmingCharacters(in: .whitespacesAndNewlines); if !clean.isEmpty { store.add(clean) }; name = "" }
                }
        }
    }
}

struct PatchProjectEditorView: View {
    @Binding var project: PatchProject
    @State private var importing = false
    @State private var error: String?
    var body: some View {
        List {
            Section("Projeto") { TextField("Nome", text: $project.name) }
            Section("Arquivos locais") {
                ForEach(project.files, id: \.self) { Label($0, systemImage: "doc") }
                Button("Importar arquivo") { importing = true }
                if let error = error { Text(error).foregroundColor(.red) }
            }
        }.navigationTitle(project.name)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
                do {
                    for url in try result.get() {
                        guard url.pathExtension.lowercased() == "3105" else { continue }
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let root = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent(project.id.uuidString, isDirectory: true)
                        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                        let target = root.appendingPathComponent(url.lastPathComponent)
                        if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: url, to: target) }
                        if !project.files.contains(url.lastPathComponent) { project.files.append(url.lastPathComponent) }
                    }
                } catch { self.error = error.localizedDescription }
            }
    }
}

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                LabeledContent("Versão", value: "1.1.1")
                LabeledContent("Versão iOS", value: UIDevice.current.systemVersion)
                Text("Reconstrução independente — armazenamento local")
            }.navigationTitle("Configurações")
        }
    }
}
