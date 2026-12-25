import SwiftUI
import Combine

struct CastEntry: Identifiable {
    let id:String
    let name:String
    let voice:String
    let profile:Int
    let count:Int
    static func entries(_ cast:Cast,backend:any SpeechBackend = VoiceRuntime.backend) -> [CastEntry] {
        var display = [String:String](), counts = [String:Int]()
        for quote in cast.quotes {
            guard let name = quote.name else { continue }
            let key = name.lowercased()
            display[key] = name == key ? (display[key] ?? key.capitalized) : name
            counts[key,default:0] += 1
        }
        return cast.names.map { key,slot in
            CastEntry(id:key,name:display[key] ?? key.capitalized,voice:backend.voices[Int(slot)],
                      profile:cast.profiles[key] ?? 0,count:counts[key] ?? 0)
        }.sorted { a,b in
            if a.count != b.count { return a.count > b.count }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

struct VoiceSettings: View {
    @ObservedObject var session:Session
    @State private var entries:[CastEntry]?
    @State private var search = ""
    @State private var candidates = false
    @State private var saveError = false
    @State private var version = 0
    private var visible:[CastEntry] {
        (entries ?? []).filter { row in
            (candidates || row.count > 0) && (search.isEmpty || row.name.localizedCaseInsensitiveContains(search) || row.voice.localizedCaseInsensitiveContains(search))
        }
    }
    var body:some View {
        TabView {
            SpeechSettings(session:session)
                .tabItem { Label("Speech",systemImage:"waveform") }
            VStack(alignment:.leading,spacing:14) {
                Text(session.title).font(.headline).lineLimit(1).truncationMode(.middle)
                HStack {
                    Label("Narrator",systemImage:"book")
                    Spacer()
                    Text(session.backend.voices[0]).fontWeight(.medium)
                }
                Divider()
                TextField("Find a character or voice",text:$search).textFieldStyle(.roundedBorder)
                Table(visible) {
                    TableColumn("Character",value: \.name)
                    TableColumn("Voice") { row in
                        Menu {
                            Button("Automatic") { choose(nil,row) }
                            Divider()
                            ForEach(1..<session.backend.voices.count,id:\.self) { slot in
                                Button(session.backend.voices[slot]) { choose(UInt8(slot),row) }
                            }
                        } label: {
                            Text(row.voice + (session.casting.memory.chosenVoice(row.id) == nil ? "" : " ✓"))
                        }
                    }
                    TableColumn("Variant") { row in
                        Text(row.profile == 0 ? "Base" : String(row.profile))
                    }.width(64)
                    TableColumn("Quotes") { row in
                        Text(row.count == 0 ? "Possible" : String(row.count)).monospacedDigit()
                    }.width(66)
                }.overlay {
                    if entries == nil { ProgressView("Indexing voices…") }
                    else if visible.isEmpty { Text("No matching characters").foregroundStyle(.secondary) }
                }
                Toggle("Include possible speakers",isOn:$candidates)
                Text(saveError ? "Could not save that voice. Check folder permissions." : "Voices are assigned automatically. Choose a different voice for any character if needed. Changes stop playback and are saved for this book.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            .padding(20)
            .tabItem { Label("Voices",systemImage:"person.wave.2") }
        }
        .frame(width:600,height:610)
        .onChange(of:session.backend.id) { _,_ in entries = nil; Task { await reload() } }
        .task(id:ObjectIdentifier(session.casting.memory)) {
            search = ""
            entries = nil
            await reload()
        }
        .onReceive(NotificationCenter.default.publisher(for:.speakerResolved).debounce(for:.milliseconds(500),scheduler:RunLoop.main)) { _ in
            Task { await reload() }
        }
    }
    private func choose(_ slot:UInt8?,_ row:CastEntry) {
        if session.mode == "voice" { session.stop() }
        session.casting.memory.choose(slot,for:row.id)
        saveError = session.casting.memory.saveFailed
        Task { await reload() }
    }
    @MainActor private func reload() async {
        version += 1
        let ticket = version
        let lines=session.book.lines, config=session.casting, engine=session.backend
        let rows = await Task.detached(priority:.utility) {
            CastEntry.entries(Cast(lines,casting:config),backend:engine)
        }.value
        guard !Task.isCancelled, ticket == version, engine.id == session.backend.id, session.casting.memory === config.memory else { return }
        entries = rows
    }
}
