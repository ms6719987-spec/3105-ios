import SwiftUI
import Security

struct Vault {
    static func read(_ name: String) -> String? {
        let query: [String: Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Teus7xKeyTest",kSecAttrAccount as String:name,kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    @discardableResult static func write(_ name:String,_ value:String) -> Bool {
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Teus7xKeyTest",kSecAttrAccount as String:name]
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status == errSecSuccess { return true }
        if status != errSecItemNotFound { return false }
        var item = query; item[kSecValueData as String] = data; item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary,nil) == errSecSuccess
    }
    static func remove(_ name:String) { SecItemDelete([kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Teus7xKeyTest",kSecAttrAccount as String:name] as CFDictionary) }
}
struct Reply: Decodable { let valido: Bool?; let expires: Double?; let erro: String? }
@main struct TestApp: App { var body: some Scene { WindowGroup { LoginView().preferredColorScheme(.dark) } } }
struct LoginView: View {
    @Environment(\.scenePhase) private var phase
    @State private var key = ""
    @State private var message = ""
    @State private var expiry: Date?
    @State private var busy = false
    @State private var now = Date()
    private let timer = Timer.publish(every:1,on:.main,in:.common).autoconnect()
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing:20) {
                Image(systemName:"shield.lefthalf.filled").font(.system(size:48)).foregroundStyle(.red)
                Text("TEUS7X").font(.system(size:36,weight:.black,design:.rounded)).foregroundStyle(.red)
                Text("TESTE DE LICENÇA").font(.caption).tracking(3).foregroundStyle(.secondary)
                if let expiry, expiry > now {
                    Text("Licença validada").foregroundStyle(.green).font(.headline)
                    let seconds = max(0,Int(expiry.timeIntervalSince(now)))
                    Text("\(seconds / 86400)d \((seconds % 86400) / 3600)h \((seconds % 3600) / 60)m").font(.system(size:30,weight:.bold,design:.monospaced))
                    Button("Verificar novamente") { Task { await validate() } }.disabled(busy)
                    Button("Sair") { Vault.remove("key"); key = ""; self.expiry = nil; message = "" }.disabled(busy)
                } else {
                    SecureField("Digite sua Key",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled().padding().background(Color.white.opacity(0.08)).cornerRadius(12)
                    Button { Task { await validate() } } label: { Text(busy ? "VALIDANDO..." : "ACESSAR").fontWeight(.bold).frame(maxWidth:.infinity).padding().background(Color.red).cornerRadius(12) }.disabled(busy || key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text("Teus7x • Ambiente de teste").font(.caption2).foregroundStyle(.secondary)
            }.padding(28).frame(maxWidth:440)
        }.onReceive(timer) { now = $0; if let expiry, expiry <= now { self.expiry = nil; message = "Licença expirada" } }
        .task { if let saved = Vault.read("key") { key = saved; await validate() } }
        .onChange(of:phase) { value in if value == .active && expiry != nil { Task { await validate() } } }
    }
    @MainActor private func validate() async {
        guard !busy else { return }; busy = true; expiry = nil; defer { busy = false }
        let entered = key.trimmingCharacters(in:.whitespacesAndNewlines)
        let device: String
        if let saved = Vault.read("device") { device = saved } else { device = UUID().uuidString; guard Vault.write("device",device) else { message = "Falha no Keychain"; return } }
        do {
            var request = URLRequest(url:URL(string:"https://teus7x-api.ms6719987.workers.dev/validate")!)
            request.httpMethod = "POST"; request.timeoutInterval = 20; request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONEncoder().encode(["key":entered,"device":device])
            let (data,response) = try await URLSession.shared.data(for:request)
            let reply = try JSONDecoder().decode(Reply.self,from:data)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, reply.valido == true, let expires = reply.expires, expires.isFinite, expires > Date().timeIntervalSince1970 * 1000, expires < 1e14 else { message = reply.erro ?? "Licença não autorizada"; return }
            guard Vault.write("key",entered) else { message = "Falha ao salvar Key"; return }
            expiry = Date(timeIntervalSince1970:expires/1000); now = Date(); message = "Validação online concluída"
        } catch { message = "Não foi possível validar. Verifique a conexão e tente novamente." }
    }
}
