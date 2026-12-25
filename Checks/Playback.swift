import Foundation
import CryptoKit
import AVFoundation

// Test through the same importer, session, selected process, player and cue timer as Play.
@MainActor func checkFilePlayback() throws {
    let session = Session()
    let engine = session.backend
    let prefix = "build/" + engine.id
    precondition(session.voiceReady,"Missing local model " + engine.id)
    let verify = CommandLine.arguments.contains("--verify-file")
    let file = URL(fileURLWithPath:"Fixtures/Return.txt")
    let digestURL = URL(fileURLWithPath:prefix+"-digests.json")
    let ticket = URL(fileURLWithPath:prefix+"-replay-folder")
    if !verify { try UUID().uuidString.write(to:ticket,atomically:true,encoding:.utf8) }
    let key = try String(contentsOf:ticket,encoding:.utf8)
    guard let uuid = UUID(uuidString:key) else { throw CocoaError(.fileReadCorruptFile) }
    session.castFolder = URL(fileURLWithPath:"build/test-casts").appendingPathComponent(uuid.uuidString)
    let start = Date()
    session.openFile(file)
    while session.mode == "import" && Date().timeIntervalSince(start)<20 {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
    precondition(session.title == "Return" && session.book.lines.count == 3)
    precondition(session.casting.memory.loaded == verify)
    session.read()
    var names = [String](), hashes = [String](), lines = [Int]()
    var seconds = 0.0, maxLag = 0.0
    session.voice!.onClip = { clip in
        let audio = try! AVAudioPlayer(data:clip.wav)
        precondition(!clip.starts.isEmpty && clip.starts.last! < audio.duration)
        print("TIME",Date().timeIntervalSince(start),"duration",audio.duration)
        seconds += audio.duration
        names.append(clip.voice.replacingOccurrences(of:"_",with:" "))
        hashes.append(Data(SHA256.hash(data:clip.wav)).base64EncodedString())
        let version = verify ? "second" : "first"
        try! clip.wav.write(to:URL(fileURLWithPath:prefix+"-\(version)-\(names.count).wav"))
        print("PLAYER",clip.voice,"attempt",clip.attempt ?? -1,hashes.last!.prefix(10))
    }
    session.voice!.onCue = { line,target,actual in
        maxLag = max(maxLag,actual-target)
        if lines.last != line { lines.append(line) }
    }
    while session.mode == "voice" && Date().timeIntervalSince(start)<360 {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
    print("METRICS",engine.id,"wall",Date().timeIntervalSince(start),"audio",seconds,"maxCueLag",maxLag)
    print("FILE",session.status,names,lines,"loaded",session.casting.memory.loaded)
    precondition(session.status == "End of text" && lines == [0,1,2])
    precondition(names == [1,0,2,0,0,1].map { engine.voices[$0] })
    let snapshot = try JSONEncoder().encode(hashes)
    if verify {
        let previous = try Data(contentsOf:digestURL)
        let originals = try JSONDecoder().decode([String].self,from:previous)
        print("MATCH BY CLIP",zip(originals,hashes).map { $0 == $1 })
        if engine.id == "kokoro" && previous != snapshot { print("FAILED exact audio match"); exit(1) }
        print("PASS voice assignments restored across launches")
    } else {
        try snapshot.write(to:digestURL,options:.atomic)
        print("PASS file import, automatic casting, synthesis, player and cues")
    }
}

// Use the same action as the Settings button. Reject stale names and invalid
// worker replies, and prove that changing models cannot reallocate this cast.
@MainActor func checkEngines() throws {
    let session = Session()
    let engines = VoiceRuntime.registered
    precondition(Set(engines.map(\.id)).count == engines.count)
    precondition(VoiceRuntime.select(["--speech-backend","missing"]) == nil)
    let source = Book("“Ready?” Mira asked. “Wait.”\n“Why?” Owen asked.")
    let config = Casting()
    config.memory.choose(7,for:"Mira")
    let cast = Cast(source.lines,casting:config)
    precondition(cast.quotes.map(\.role) == [7,7,2])
    for engine in engines {
        precondition(engine.voices.count == 9 && Set(engine.voices).count == 9)
        session.mode = "voice"
        session.use(engine)
        precondition(session.mode.isEmpty && session.backend.id == engine.id)
        let entries = CastEntry.entries(cast,backend:session.backend)
        precondition(entries.first { $0.id == "mira" }?.voice == engine.voices[7])
        for cues:[Double] in [[],[-1],[1,0],[.infinity],[.nan]] {
            let reply = Rendered(wav:Data([1]),starts:cues,voice:engine.voices[0],attempt:nil)
            precondition((try? VoiceRuntime.validate(reply,role:0,backend:engine)) == nil)
        }
        let wrong = Rendered(wav:Data([1]),starts:[0],voice:engine.voices[1],attempt:nil)
        precondition((try? VoiceRuntime.validate(wrong,role:0,backend:engine)) == nil)
        if let mlx = engine as? MLXBackend {
            precondition(!mlx.matches(URL(fileURLWithPath:"Fixtures")))
            precondition(!MLXBackend.supports(URL(fileURLWithPath:"/usr/bin/true"),type:mlx.modelType))
        }
        print("PASS selection, stop, cast and timing validation",engine.id,"ready",session.voiceReady)
    }
}

// A deliberate non-default choice makes it impossible to pass this check by
// simply rebuilding the automatic cast every time we open the book.
@MainActor func checkJake() throws {
    let session = Session(), engine = session.backend
    let reopen = CommandLine.arguments.contains("--verify-jake")
    let prefix = "build/jake-" + engine.id
    let ticket = URL(fileURLWithPath:prefix+"-ticket")
    if !reopen { try UUID().uuidString.write(to:ticket,atomically:true,encoding:.utf8) }
    let uuid = UUID(uuidString:try String(contentsOf:ticket,encoding:.utf8))!
    session.castFolder = URL(fileURLWithPath:"build/test-casts").appendingPathComponent(uuid.uuidString)
    let opener = "“The road follows the river,” Jake said. “We can reach the bridge by noon.”"
    let others = ["Mira","Carmen","Owen","Theo","Lena","Hana","Felix","Ravi","Tess","Nora","Iris","Sam"]
    let gap = String(repeating:"The evening mist settled over the distant hills.\n",count:1200)
    let middle = others.map { "“I can see the boat,” "+$0+" said." }.joined(separator:"\n")
    let text = opener+"\n"+middle+"\n"+gap+"“We should turn back,” Carmen said.\n"+opener+"\n“There's another way.”\nJake whispered."
    session.load(text,name:reopen ? "Renamed" : "Original")
    let memory = session.casting.memory
    precondition(memory.loaded == reopen && session.voiceReady)
    if !reopen {
        let original = Cast(session.book.lines,casting:session.casting)
        precondition(original.names["jake"] == 2)
        memory.choose(6,for:"Jake")
    }
    precondition(memory.chosenVoice("Jake") == 6 && !memory.saveFailed)
    let cast = Cast(session.book.lines,casting:session.casting)
    let jake = cast.quotes.filter { $0.name == "Jake" }
    print("Jake",engine.id,engine.voices[6],"restored",memory.loaded,"cast",cast.names.count,"lines",jake.map(\.first),"roles",jake.map(\.role))
    precondition(jake.count == 5 && jake[2].first-jake[0].first > 1200)
    for quote in jake {
        let request = Segment.make(session.book.lines,from:Position(line:quote.first,offset:quote.startOffset),cast:cast)!.request
        precondition(request.role == 6 && (request.profile ?? 0) == 0)
    }
    let first = reopen ? jake[2].first-1 : 0
    session.select(first)
    session.read()
    var clips = [Rendered]()
    session.voice!.onClip = { clips.append($0) }
    let count = reopen ? 7 : 3
    let deadline = Date().addingTimeInterval(180)
    while session.mode == "voice" && clips.count < count && Date() < deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
    session.stop()
    let start = reopen ? 2 : 0
    print("PLAYED",clips.map(\.voice))
    precondition(clips.count == count && clips[start+1].voice == engine.voices[0])
    if reopen { precondition(clips[0].voice != engine.voices[6]) }
    let positions:[Int] = reopen ? [2,4,5] : [0,2]
    for i in positions.indices {
        let clip = clips[positions[i]]
        precondition(clip.voice == engine.voices[6] && !clip.starts.isEmpty)
        let path = prefix+"-"+String(i)
        if reopen && i < 2 {
            let saved = try Data(contentsOf:URL(fileURLWithPath:path+".wav"))
            print("Repeated dialogue",i,"identical audio",saved == clip.wav)
        }
        try clip.wav.write(to:URL(fileURLWithPath:path+(reopen ? "-late" : "")+".wav"))
    }
    print("PASS Jake continuity",engine.title)
}

// Stop on dialogue sharing a visual line with narration. Restart with a
// new worker. Label-only assertions would miss replay of the wrong audio.
@MainActor func checkResumePlayback() {
    let session = Session()
    let source = "Mira said, “Look at the light!”"
    session.load(source,name:"Mixed line",fileID:UUID().uuidString)
    let voices = session.backend.voices
    precondition(session.book.lines.count == 1)
    func run(_ roles:[Int],cached:Bool) -> Data {
        let start = Date()
        session.read()
        var clips = [Rendered]()
        var cues = 0
        session.voice?.onClip = { clips.append($0) }
        session.voice?.onCue = { line,_,_ in
            precondition(line == 0)
            cues += 1
        }
        while session.mode == "voice" && cues < roles.count && Date().timeIntervalSince(start) < 120 {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        let hits = session.voice?.cacheHits ?? -1
        print("RESUME",Date().timeIntervalSince(start),session.status,clips.map(\.voice),"hits",hits)
        precondition(cues == roles.count && hits == (cached ? 1 : 0))
        precondition(clips.map { $0.voice.replacingOccurrences(of:"_",with:" ") } == roles.map { voices[$0] })
        if clips.count == 2 { precondition(clips[0].wav != clips[1].wav) }
        session.stop()
        return clips.last!.wav
    }
    let original = run([0,1],cached:false)
    let replay = run([1],cached:true)
    precondition(original == replay)
    session.casting.memory.choose(3,for:"Mira")
    session.select(0)
    session.find("Look at")
    let changed = run([3],cached:false)
    precondition(changed != original)
    print("PASS mixed-line Stop/Play, exact audio reuse, search and voice override")
}
