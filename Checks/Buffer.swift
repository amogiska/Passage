import Foundation

// Replay one existing synthetic test WAV through the real worker protocol.
// This is a queue test, independent of the speed of the installed models.
private struct BufferWorker:SpeechBackend {
    let id = "fixture", title = "Fixture", directory = "Fixture"
    let voices = (0...8).map { "Voice\($0)" }
    let path:String
    let fail:Int
    func ready(at root:URL) -> Bool { true }
    func prepare(_ process:Process,at root:URL,bundle:Bundle) throws {
        process.executableURL = bundle.executableURL
        process.arguments = ["--test","--buffer-worker",path,String(fail)]
    }
}

func runBufferWorker() throws {
    let args = CommandLine.arguments
    let audio = try Data(contentsOf:URL(fileURLWithPath:args[args.count-2]))
    var n = 0
    while let line = readLine() {
        let u = try JSONDecoder().decode(Utterance.self,from:Data(line.utf8))
        n += 1
        if n == Int(args.last!) { return }
        Thread.sleep(forTimeInterval:0.06)
        let reply = Rendered(wav:audio,starts:[0],voice:"Voice\(u.role)",attempt:0)
        var packet = try JSONEncoder().encode(reply)
        packet.append(10)
        try FileHandle.standardOutput.write(contentsOf:packet)
    }
}

@MainActor func checkBuffer() {
    let stats = "Name: Mira Class: [Forest Ranger 4] Health: 42/48 Mana: 6/10 Energy: 90/100 Strength: 20 Dexterity: 30 Luck: 4"
    let rows = Book(stats).lines
    var position = Position(line:0), chunks = [String]()
    while let part = Segment.make(rows,from:position) {
        chunks.append(part.request.text)
        position = part.next
    }
    precondition(chunks == ["Name: Mira Class: [Forest Ranger 4]",
                            "Health: 42/48 Mana: 6/10 Energy: 90/100",
                            "Strength: 20 Dexterity: 30 Luck: 4"])
    precondition(chunks.joined(separator:" ") == stats)
    for sample in ["Name: Mira Class: Ranger Health: 42 / 48 Mana: 4",
                   "Name: Mira Class: Ranger Health: 42 points Mana: 4",
                   "She read the label: Warning: 20 minutes before sunrise you must leave."] {
        let first = Segment.make(Book(sample).lines,from:Position(line:0))!
        precondition(!first.request.text.hasSuffix("42") && !first.request.text.hasSuffix("20"))
    }
    let prose = "She folded the map along the old creases and slipped it into her coat before she left the room."
    let wrapped = Segment.make(Book(prose).lines,from:Position(line:0))!
    precondition(wrapped.marks.count > 1 && wrapped.request.text == prose)
    print("PASS complete numeric fields and uninterrupted wrapped prose")
    let path = URL(fileURLWithPath:CommandLine.arguments.last!).path
    let lines = Book("Mira said, “Wait!”\nOwen said, “Why?”\nMira said, “Go!”").lines
    for failure in [0,4,-1,-2] {
        var heard = [String](), cues = [Int](), end = "", progress = 0
        var waits = [Position]()
        let worker = BufferWorker(path:path,fail:failure)
        let recent = RecentSpeech()
        if failure == -2 {
            // A single cached tag must not bypass preparation of its dialogue.
            let tag = Segment.make(lines,from:Position(line:0),cast:Cast(lines))!
            let wav = try! Data(contentsOf:URL(fileURLWithPath:path))
            recent.remember(tag.request,Rendered(wav:wav,starts:[0],voice:"Voice0",attempt:0))
        }
        let narrator = Narrator(lines,backend:worker,recent:recent,update:{ i,_,_ in cues.append(i) },finish:{ end=$0 })
        narrator.setSpeed(failure == -2 ? 15 : 20)
        var firstHits = 0
        narrator.onClip = { [weak narrator] clip in
            if heard.isEmpty { firstHits = narrator?.cacheHits ?? 0 }
            heard.append(clip.voice)
        }
        narrator.onProgress = { _ in
            precondition(heard.isEmpty && cues.isEmpty)
            progress += 1
        }
        narrator.onBuffering = { waits.append($0) }
        try! narrator.start(0)
        let deadline = Date().addingTimeInterval(35)
        while end.isEmpty && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
            if failure == -1 && progress > 0 { break }
        }
        narrator.stop()
        precondition(progress > 0)
        if failure == -2 {
            // “Mira said” also occurs later. Only the first clip proves
            // that playback started from the pre-seeded cache entry.
            print("CACHE first",firstHits,"total",narrator.cacheHits,"progress",progress)
            precondition(firstHits == 1)
            print("PASS cached lead-in buffers before 1.5× playback")
        }
        if failure == -1 {
            RunLoop.main.run(until:Date().addingTimeInterval(0.25))
            precondition(heard.isEmpty && cues.isEmpty && end.isEmpty)
        } else if failure == 4 {
            precondition(end.contains("failed") && waits.count == 1 && waits[0].line == 1 && waits[0].offset == 2)
            precondition(heard == ["Voice0","Voice1","Voice0"] && cues == [0,0,1])
        } else {
            precondition(end == "End of text" && waits.isEmpty && cues == [0,0,1,1,2,2])
            precondition(heard == ["Voice0","Voice1","Voice0","Voice2","Voice0","Voice1"])
        }
    }
    print("PASS buffer ordering, 2× cues, EOF, queued worker failure and cancellation")
}
