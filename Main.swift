import SwiftUI
import UniformTypeIdentifiers

let sample = """
At six in the morning the last lamp on the pier went out. Ellen folded the chart along its old creases and slipped it into her coat. Beyond the breakwater the water had turned the color of slate.
“You came back,” said a voice from the steps.
She turned. A man in a green wool cap was lifting a wooden box from the bottom of a rowing boat. On its lid someone had painted a small white bird.
“I promised I would,” she said. “Did you find the bell?”
He set the box down gently on the stones. For a moment they heard only the tide running out through the piles. Then a single clear note rose from inside the box.
Across the harbor, every window in the abandoned station lit up at once.
The man took off his cap. “It started yesterday at noon. Every time a boat came in, the lights went on. I thought you might remember what that meant.”
Ellen could remember the station as it had been when she was small. She could picture the high brass clock and the benches beneath it, the narrow counter where her father sold tickets for the crossing. But the sound was new.
She knelt beside the box and traced the outline of the bird with one cold finger. There was a tiny hinge where the wing joined the body. When she pressed it the lid swung open.
Inside lay a circle of polished glass with a brass handle on one side. Through it she could see the stones of the pier, the salt in the cracks and the thread of a fishing line. She lifted it toward the station.
A woman in a red coat stood on the platform. She carried a leather suitcase in one hand and a bundle of letters in the other. She was looking straight at Ellen.
Without the glass the platform was empty.
Ellen held out the lens to the boatman. He shook his head and stepped back into the boat. “I have seen enough for one day.”
The station clock began to strike. Its hands had been missing for thirty years.
"""

final class Session: ObservableObject {
    @Published var backend:any SpeechBackend = VoiceRuntime.backend
    @Published var voiceReady = VoiceRuntime.available
    func use(_ engine:any SpeechBackend, remember:Bool = true) {
        if mode == "voice" { stop("Playback stopped") }
        recent = RecentSpeech()
        backend = engine
        voiceReady = VoiceRuntime.ready(engine)
        if remember && !CommandLine.arguments.contains("--test") && !CommandLine.arguments.contains("--preview") {
            UserDefaults.standard.set(engine.id,forKey:"speechEngine")
        }
        if mode.isEmpty { status = engine.title + (voiceReady ? " · Ready" : " · Check Settings → Speech") }
    }
    @Published var book = Book(sample)
    @Published var title = "The harbor"
    @Published var line = 0
    @Published var status = "Select a line to start there"
    @Published var mode = ""
    @Published var speedStep = 10 {
        didSet { voice?.setSpeed(speedStep) }
    }
    var speedLabel:String { "\(speedStep / 10).\(speedStep % 10)×" }
    var castFolder = CommandLine.arguments.contains("--test") ?
        URL(fileURLWithPath:"build/test-casts",isDirectory:true) :
        VoiceRuntime.support.appendingPathComponent("Casts",isDirectory:true)
    var casting = Casting()
    var importing:Progress?
    var cursor = 0
    private var resumeOffset = 0
    private var waitingFor:Position?
    init() {
        if CommandLine.arguments.contains("--preview"),
           let path = ProcessInfo.processInfo.environment["PASSAGE_PREVIEW_CASTS"], path.hasPrefix("/") {
            castFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        if !CommandLine.arguments.contains("--test"), !CommandLine.arguments.contains("--speech-backend"),
           let saved = UserDefaults.standard.string(forKey:"speechEngine"),
           let engine = VoiceRuntime.registered.first(where:{ $0.id == saved }), VoiceRuntime.ready(engine) {
            use(engine,remember:false)
        }
        if voiceReady, let url = Bundle.main.url(forResource:"dialogue",withExtension:"txt"),
           let demo = try? String(contentsOf:url,encoding:.utf8) {
            book = Book(demo)
            title = "The last train"
        }
    }
    private var recent = RecentSpeech()
    var voice:Narrator?
    var mic:Listener?
    func stop(_ message:String = "Stopped") {
        importing?.cancel()
        importing = nil
        voice?.stop()
        mic?.stop()
        voice = nil
        mic = nil
        mode = ""
        status = message
    }
    func select(_ i:Int) {
        stop("Ready")
        line = min(book.lines.count-1,max(0,i))
        cursor = book.starts[line]
        resumeOffset = 0
        waitingFor = nil
    }
    func find(_ query:String) {
        let terms = normalized(query)
        guard let first = terms.first else { return }
        let hits = book.positions[first] ?? []
        func matches(_ i:Int) -> Bool {
            i + terms.count <= book.words.count && book.words[i..<(i+terms.count)].elementsEqual(terms)
        }
        if let i = hits.first(where:{ $0 > cursor && matches($0) }) ?? hits.first(where:matches) {
            select(book.lineOf[i])
            cursor = i
            var word = book.starts[line]
            for (offset,token) in book.lines[line].text.split(separator:" ").enumerated() {
                word += normalized(String(token)).count
                if word > i { resumeOffset = offset; break }
            }
            status = "Found · Return for next match"
        } else { status = "Phrase not found" }
    }
    func follow(_ text:String) {
        guard let found = book.match(text,near:cursor) else { status = "Listening · looking for a match"; return }
        resumeOffset = 0
        waitingFor = nil
        cursor = found
        line = book.lineOf[found]
        status = "Following narration"
    }
    func listen() {
        stop("Listening · waiting for speech")
        mode = "mic"
        mic = Listener(hear:{ [weak self] in self?.follow($0) },fail:{ [weak self] in self?.stop($0) })
        mic?.start()
    }
    func read() {
        stop("Preparing local voice…")
        mode = "voice"
        voice = Narrator(book.lines,casting:casting,backend:backend,recent:recent,update:{ [weak self] i,delivery,voice in
            guard let self else { return }
            self.waitingFor = nil
            self.resumeOffset = self.voice?.resumeOffset ?? 0
            self.line = i
            self.cursor = self.book.starts[i]
            self.status = voice + " · \(delivery.rawValue)" + (self.casting.memory.saveFailed ? " · Cast not saved" : "")
        },finish:{ [weak self] in self?.stop($0) })
        voice?.setSpeed(speedStep)
        voice?.onProgress = { [weak self] seconds in
            self?.status = "Preparing narration · \(seconds)s buffered"
        }
        voice?.onBuffering = { [weak self] next in
            self?.waitingFor = next
            self?.status = "Preparing next passage…"
        }
        let start = waitingFor ?? Position(line:line,offset:resumeOffset)
        do { try voice?.start(start.line,offset:start.offset) } catch { stop("Could not launch local voice") }
    }
    func load(_ text:String,name:String,fileID:String? = nil) {
        guard text.utf8.count <= 8<<20 else { stop("Text exceeds 8 MiB"); return }
        let b = Book(text)
        guard !b.words.isEmpty else { stop("No readable text found"); return }
        casting = Casting(memory:SpeakerMemory(source:fileID ?? text,folder:castFolder))
        recent = RecentSpeech()
        book = b
        title = name
        select(0)
        if casting.memory.loaded { status = "Cast restored" }
    }
    func open() {
        stop()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText,.pdf,.html,UTType(filenameExtension:"webarchive")!,UTType(filenameExtension:"epub")!,UTType(filenameExtension:"xhtml")!]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFile(url)
    }
    func openFile(_ url:URL,chapter:Int? = nil,startLine:Int? = nil) {
        guard url.isFileURL else { return }
        stop()
        mode = "import"
        status = "Opening locally…"
        let job = Progress(totalUnitCount:1)
        importing = job
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                var identity:String?
                let source = try readBook(url,fingerprint:{ identity = $0 }) { current,total in
                    DispatchQueue.main.async {
                        if self.importing === job { self.status = "PDF · page \(current) of \(total)" }
                    }
                    return !job.isCancelled
                }
                let fileID = identity
                guard !job.isCancelled else { return }
                DispatchQueue.main.async {
                    guard self.importing === job else { return }
                    self.load(source,name:url.deletingPathExtension().lastPathComponent,fileID:fileID)
                    if let number = startLine, number > 0, number <= self.book.lines.count {
                        self.select(number-1)
                        self.status = "Dialogue ready"
                        let cast = Cast(self.book.lines,casting:self.casting)
                        let roles = cast.quotes.filter { $0.first >= self.line }.prefix(5).map(\.role)
                        fputs("Ready at line \(self.line+1), roles \(roles)\n",stderr)
                    } else if let chapter, let first = self.book.chapterStart(chapter) {
                        self.select(first)
                        self.status = "Chapter \(chapter) · Ready"
                        let args = CommandLine.arguments
                        if let k = args.firstIndex(of:"--dialogue"), args.indices.contains(k+2) {
                            let names = Set(args[(k+1)...(k+2)].map { $0.lowercased() })
                            let end = self.book.chapterStart(chapter+1) ?? self.book.lines.count
                            let turns = Cast(self.book.lines,casting:self.casting).quotes
                            for (a,b) in zip(turns,turns.dropFirst()) where a.first >= first && b.first < end {
                                guard let x = a.name, let y = b.name, x != y,
                                      Set([x.lowercased(),y.lowercased()]) == names else { continue }
                                self.select(a.first)
                                self.status = "Chapter \(chapter) · Dialogue ready"
                                fputs("Dialogue ready at line \(self.line+1), roles \(a.role), \(b.role)\n",stderr)
                                break
                            }
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    if self.importing === job {
                        self.stop(error as? ImportError == .protectedPDF ? "PDF locked or copying unavailable" : "Unable to import. Try copying readable text.")
                    }
                }
            }
        }
    }
    func article() {
        let board = NSPasteboard.general
        if let data = board.data(forType:.html), data.count < 16<<20,
           let source = try? html(data), !normalized(source).isEmpty {
            load(source,name:"Web article")
        } else { paste() }
    }
    func paste() {
        guard let text = NSPasteboard.general.string(forType:.string) else { stop("Copy article text first"); return }
        if !text.contains(where: \.isWhitespace), let scheme = URL(string:text)?.scheme, ["http","https"].contains(scheme) {
            stop("Copy the article text instead of its URL")
            return
        }
        load(text,name:"Copied text")
    }
}

struct Pages:View {
    @ObservedObject var s:Session
    let layout:Spread
    var body:some View {
        let first = layout.first(s.line)
        HStack(spacing:72) {
            ForEach(0..<layout.columns,id:\.self) { col in
                let start = first + col*layout.rows
                VStack(spacing:0) {
                    ForEach(0..<layout.rows,id:\.self) { row in
                        let i = start+row
                        if i < s.book.lines.count {
                            let l = s.book.lines[i]
                            Text(verbatim:l.text)
                                .font(Font(face)).foregroundStyle(Color(white:0.62))
                                .lineLimit(1).minimumScaleFactor(0.55)
                                .padding(.leading,l.indent ? 26 : 0)
                                .frame(width:column,height:leading,alignment:.leading)
                                .overlay(i == s.line ? Color(red:1,green:0.96,blue:0.04).opacity(0.25) : Color.clear)
                                .contentShape(Rectangle()).onTapGesture { s.select(i) }
                        } else { Color.clear.frame(width:column,height:leading) }
                    }
                    Text(start < s.book.lines.count ? String(start/layout.rows+1) : "")
                        .font(.caption.bold()).foregroundStyle(.gray).padding(.top,17)
                }
            }
        }
    }
}
struct SpeedControl:View {
    @ObservedObject var s:Session
    var body:some View {
        HStack(spacing:7) {
            Text("Speed")
            Button { s.speedStep -= 1 } label: { Image(systemName:"minus") }
                .disabled(s.speedStep <= 10).accessibilityLabel("Slower")
            Slider(value:Binding(get:{ Double(s.speedStep) },
                                 set:{ s.speedStep = Int($0.rounded()) }),
                   in:10...20,step:1)
                .frame(width:126).accessibilityLabel("Read-aloud speed")
                .accessibilityValue(s.speedLabel)
            Button { s.speedStep += 1 } label: { Image(systemName:"plus") }
                .disabled(s.speedStep >= 20).accessibilityLabel("Faster")
            Button(s.speedLabel) { s.speedStep = 10 }
                .monospacedDigit().help("Reset speed to 1.0×")
                .accessibilityLabel("Reset speed to 1.0×").accessibilityValue(s.speedLabel)
        }.controlSize(.small).foregroundStyle(.primary)
    }
}

struct Reader:View {
    @State private var didOpen = false
    @ObservedObject var s:Session
    @State private var query = ""
    @FocusState private var finding:Bool
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Button("Open…",systemImage:"book",action:s.open).keyboardShortcut("o")
                Button("Paste",systemImage:"doc.on.clipboard",action:s.paste).keyboardShortcut("v")
                Button("Paste Article",systemImage:"safari",action:s.article)
                    .help("Copy a website or blog in your browser, then click here")
                Spacer()
                if s.mode.isEmpty {
                    TextField("Find phrase",text:$query)
                        .textFieldStyle(.roundedBorder).frame(minWidth:80,maxWidth:220)
                        .focused($finding).onSubmit { s.find(query) }
                        .onExitCommand { finding = false }
                    Spacer()
                    Button("Follow audio",systemImage:"waveform") { finding = false; s.listen() }.keyboardShortcut("l").help("Follow an external audiobook through the microphone")
                    Button("Play",systemImage:"play.fill") { finding = false; s.read() }.buttonStyle(.borderedProminent).help("Read aloud from the selected line with automatic character voices").keyboardShortcut("r").disabled(!s.voiceReady)
                } else {
                    Button("Stop",systemImage:"stop.fill") { s.stop() }.keyboardShortcut(.space,modifiers:[])
                }
            }.padding(16)
            GeometryReader { g in
                let layout = Spread(g.size)
                Pages(s:s,layout:layout).frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay(alignment:.bottom) {
                    HStack {
                        Button { s.select(layout.first(s.line)-layout.capacity) } label:{ Image(systemName:"chevron.left") }
                            .accessibilityLabel("Previous page").disabled(layout.first(s.line)==0).keyboardShortcut(.leftArrow,modifiers:[])
                        Button { s.select(layout.first(s.line)+layout.capacity) } label:{ Image(systemName:"chevron.right") }
                            .accessibilityLabel("Next page").disabled(layout.first(s.line)+layout.capacity >= s.book.lines.count).keyboardShortcut(.rightArrow,modifiers:[])
                        Spacer()
                        if s.mode.isEmpty || s.mode == "voice" {
                            SpeedControl(s:s)
                            Spacer()
                        }
                        Text(!s.voiceReady && s.mode.isEmpty ? (s.backend.id == "kokoro" ? "Open Install Passage for voices" : "Speech backend unavailable") : s.status).lineLimit(1)
                    }.font(.callout).foregroundStyle(.secondary).padding(.horizontal,16).offset(y:36)
                }
            }.padding(.bottom,49)
        }
        .background(.black).preferredColorScheme(.dark)
        .frame(minWidth:875,minHeight:400)
        .onAppear {
            guard !didOpen else { return }
            didOpen = true
            let args = CommandLine.arguments
            if let idx = args.firstIndex(of:"--book"), args.indices.contains(idx+1) {
                let chapter = args.firstIndex(of:"--chapter").flatMap { args.indices.contains($0+1) ? Int(args[$0+1]) : nil }
                let startLine = args.firstIndex(of:"--line").flatMap { args.indices.contains($0+1) ? Int(args[$0+1]) : nil }
                s.openFile(URL(fileURLWithPath:args[idx+1]),chapter:chapter,startLine:startLine)
            }
        }
        .navigationTitle(s.title)
        .onDisappear { s.stop() }
    }
}
struct Passage: App {
    @StateObject private var session = Session()
    var body:some Scene {
        Window("Passage",id:"reader") {
            Reader(s:session).onAppear {
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps:true)
            }
        }.defaultSize(width:1210,height:820)
        Settings { VoiceSettings(session:session) }
    }
}
@main struct Entry {
    @MainActor static func main() throws {
        guard restrictNetwork() == 0 else {
            fputs("Passage could not block networking. Launch cancelled.\n",stderr)
            exit(1)
        }
        signal(SIGPIPE,SIG_IGN)
        #if PASSAGE_TESTS
        if CommandLine.arguments.contains("--test") { try tests(); return }
        #endif
        if CommandLine.arguments.contains("--check-voice") {
            guard VoiceRuntime.available else { throw ImportError.invalid }
            var result = "", played = [String]()
            let narrator = Narrator(Book("“Are you there?” Mira asked.").lines,casting:Casting(),
                update:{ _,_,voice in played.append(voice) },finish:{ result=$0 })
            defer { narrator.stop() }
            try narrator.start(0)
            let deadline = Date().addingTimeInterval(120)
            while result.isEmpty && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
            guard result == "End of text", played.first?.contains(VoiceRuntime.backend.voices[1]) == true,
                  played.last?.contains(VoiceRuntime.backend.voices[0]) == true else { throw ImportError.invalid }
            print("Playback check passed",VoiceRuntime.backend.title,played)
            return
        }
        Passage.main()
    }
}
