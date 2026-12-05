import SwiftUI
import AVKit

struct Film: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let subtitle: String
    let symbol: String
    let color: String
    let query: String
    var tint: Color { switch color { case "red": return .red; case "blue": return .blue; case "purple": return .purple; case "orange": return .orange; default: return .teal } }
}
let films = [Film(name:"John Wick 4",subtitle:"Ação • 2023",symbol:"building.2.crop.circle",color:"red",query:"John Wick Chapter 4 Lionsgate official trailer"),Film(name:"Stranger Things",subtitle:"Série",symbol:"cloud.bolt.fill",color:"red",query:"Stranger Things Netflix official trailer"),Film(name:"Wandinha",subtitle:"Série",symbol:"umbrella.fill",color:"purple",query:"Wednesday Netflix official trailer"),Film(name:"La Casa de Papel",subtitle:"Série",symbol:"theatermasks.fill",color:"orange",query:"Money Heist Netflix official trailer"),Film(name:"Black Mirror",subtitle:"Série",symbol:"sparkles.tv",color:"blue",query:"Black Mirror Netflix official trailer"),Film(name:"Lupin",subtitle:"Série",symbol:"building.columns.fill",color:"orange",query:"Lupin Netflix official trailer"),Film(name:"Ozark",subtitle:"Série",symbol:"bird.fill",color:"teal",query:"Ozark Netflix official trailer")]
@main struct CineApp: App { var body: some Scene { WindowGroup { Home().preferredColorScheme(.dark) } } }
struct Home: View {
    @AppStorage("favorites") var saved = ""
    @AppStorage("history") var history = ""
    @State var tab = 0
    @State var search = false
    @State var profile = false
    @State var query = ""
    @State var selected: Film?
    @Environment(\.openURL) var openURL
    var favorites: [String] { saved.split(separator:"|").map(String.init) }
    func toggle(_ f: Film) { var a = favorites; if a.contains(f.id) { a.removeAll { $0 == f.id } } else { a.append(f.id) }; saved = a.joined(separator:"|") }
    func play(_ f: Film) { var a = history.split(separator:"|").map(String.init); a.removeAll { $0 == f.id }; a.insert(f.id,at:0); history = a.joined(separator:"|"); var c = URLComponents(string:"https://www.youtube.com/results")!; c.queryItems = [URLQueryItem(name:"search_query",value:f.query)]; if let u = c.url { openURL(u) } }
    var body: some View {
        VStack(spacing:0) {
            HStack { Text("CINE").font(.system(size:30,weight:.black)).foregroundStyle(.red); Spacer(); Button { search.toggle() } label: { Image(systemName:"magnifyingglass") }; Button { profile = true } label: { Image(systemName:"person.crop.circle.fill").foregroundStyle(.red) } }.font(.title2).padding(.horizontal,18).padding(.vertical,12)
            if search { TextField("Pesquisar filmes e séries",text:$query).textFieldStyle(.roundedBorder).padding(.horizontal) }
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    if search && !query.isEmpty { section("Resultados",films.filter { $0.name.localizedCaseInsensitiveContains(query) }) }
                    else if tab == 0 {
                        hero
                        section("Populares no Cine",Array(films[1...3]))
                        section("Séries em destaque",Array(films[4...6]))
                        let recent = history.split(separator:"|").compactMap { id in films.first { $0.id == String(id) } }
                        if !recent.isEmpty { section("Trailers visitados",recent) }
                    } else if tab == 1 { section("Em alta",films) }
                    else if tab == 2 { section("Catálogo",Array(films.reversed())) }
                    else { section("Minha lista",films.filter { favorites.contains($0.id) }) }
                }.padding(.horizontal,16).padding(.bottom,20)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            HStack { ForEach(0..<4) { i in Button { tab = i; search = false; query = "" } label: { VStack(spacing:5) { Image(systemName:["house.fill","play.rectangle.on.rectangle","film.stack","bookmark.fill"][i]).font(.title2); Text(["Início","Em alta","Catálogo","Minha lista"][i]).font(.caption) }.frame(maxWidth:.infinity).foregroundStyle(tab == i ? Color.red : Color.gray) } } }.padding(.vertical,12)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top).background(Color.black.ignoresSafeArea()).foregroundStyle(.white)
        .sheet(item:$selected) { f in VStack(spacing:20) { poster(f).frame(width:180,height:250); Text(f.name).font(.largeTitle.bold()); Text(f.subtitle); Button("Buscar trailer oficial") { play(f) }.buttonStyle(.borderedProminent).tint(.red); Button(favorites.contains(f.id) ? "Remover da lista" : "Adicionar à lista") { toggle(f) }; Button("Fechar") { selected = nil } }.padding() }
        .sheet(isPresented:$profile) { VStack(spacing:24) { Image(systemName:"person.crop.circle").font(.system(size:70)); Text("Meu perfil").font(.title.bold()); Button("Minha lista") { tab = 3; profile = false }; Button("Limpar histórico",role:.destructive) { history = "" }; Button("Fechar") { profile = false } }.padding() }
    }
    var hero: some View { let f = films[0]; return VStack(alignment:.leading,spacing:14) { ZStack(alignment:.bottomLeading) { LinearGradient(colors:[.red.opacity(0.5),.black],startPoint:.topTrailing,endPoint:.bottomLeading); AsyncImage(url: URL(string:"https://image.tmdb.org/t/p/w780/h8gHn0OzBoaefsYseUByqsmEDMY.jpg")) { image in image.resizable().scaledToFill() } placeholder: { Color(white:0.12) }.frame(maxWidth:.infinity).clipped(); LinearGradient(colors:[.clear,.black.opacity(0.85)],startPoint:.top,endPoint:.bottom); VStack(alignment:.leading) { Text("CINE • FILME").foregroundStyle(.red).font(.caption.bold()); Text("JOHN WICK 4").font(.system(size:30,weight:.black)); Text("Ação • 2023").foregroundStyle(.gray) }.padding(12) }.frame(height:190).clipped().clipShape(RoundedRectangle(cornerRadius:12)); HStack { Button { play(f) } label: { Label("Trailer",systemImage:"play.fill").frame(maxWidth:.infinity).padding(12).background(.white).foregroundStyle(.black).cornerRadius(8) }; Button { toggle(f) } label: { Label("Minha lista",systemImage:favorites.contains(f.id) ? "checkmark" : "plus").frame(maxWidth:.infinity).padding(12).background(Color(white:0.16)).cornerRadius(8) } }.font(.subheadline.bold()) } }
    func section(_ title:String,_ items:[Film]) -> some View { VStack(alignment:.leading,spacing:12) { Text(title).font(.system(size:19,weight:.semibold)); if items.isEmpty { Text("Nenhum título nesta seção.").foregroundStyle(.gray) }; LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:12) { ForEach(items) { f in Button { selected = f } label: { Color.clear.aspectRatio(0.70,contentMode:.fit).overlay { poster(f) }.clipped() }.buttonStyle(.plain) } } } }
    func poster(_ f:Film) -> some View { ZStack(alignment:.bottomLeading) { LinearGradient(colors:[f.tint.opacity(0.8),.black],startPoint:.topTrailing,endPoint:.bottomLeading); GeometryReader { g in Image(f.name.replacingOccurrences(of:" ",with:"")).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height).clipped() }; LinearGradient(colors:[.clear,.black.opacity(0.15),.black.opacity(0.95)],startPoint:.top,endPoint:.bottom); VStack(alignment:.leading,spacing:3) { Text(f.name.uppercased()).font(.caption.bold()).foregroundStyle(.white); Text(f.subtitle).font(.caption2).foregroundStyle(.gray) }.padding(8) }.clipShape(RoundedRectangle(cornerRadius:10)) }
}
