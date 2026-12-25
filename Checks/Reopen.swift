import Foundation

// Run --reopen followed by --reopen --verify-reopen in separate processes.
// The fixture contains no user data. Deliberately seed one nondefault voice
// so a fresh deterministic allocation cannot masquerade as a restored cast.
@MainActor func checkReopen() throws {
    func check(_ ok:Bool,_ label:String) {
        guard ok else { print("FAILED reopen",label); exit(1) }
        print("PASS reopen",label)
    }
    let verify = CommandLine.arguments.contains("--verify-reopen")
    let fm = FileManager.default
    let root = URL(fileURLWithPath:"build/reopen-check",isDirectory:true)
    let ticket = root.appendingPathComponent("latest")
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    let run:UUID
    if verify {
        let saved = try String(contentsOf:ticket,encoding:.utf8)
        guard let uuid = UUID(uuidString:saved) else { throw CocoaError(.fileReadCorruptFile) }
        run = uuid
    } else {
        run = UUID()
    }
    let suite = root.appendingPathComponent(run.uuidString,isDirectory:true)
    let folder = suite.appendingPathComponent("casts",isDirectory:true)
    let baseline = suite.appendingPathComponent("assignments.json")
    let firstLayout = [Line(text:"The lantern went out.",indent:true),
                       Line(text:"“Did you see it?”",indent:true),
                       Line(text:"“Did you see it?”",indent:true)]
    let secondLayout = [Line(text:"The lantern",indent:true),Line(text:"went out.",indent:false)] +
                       firstLayout.dropFirst()
    let turns = Cast(verify ? secondLayout : firstLayout).quotes
    let old = SpeakerMemory(source:"reflow",folder:folder.appendingPathComponent("reflow"))
    check(turns.count == 2 && turns[0].id != turns[1].id,"repeated words have separate identities")
    if !verify {
        old[turns[0].id] = "Mira"
        old[turns[1].id] = "Owen"
        old.store(["absent":1,"missing":1],["absent":0,"missing":2])
    }
    let recalled = turns.map { old.answer($0.id,candidates:["Owen","Mira"]) }
    check(recalled == ["Mira","Owen"],"turn identity survives reflow")
    let added = Cast(Book("“Hello,” Tess said.").lines,casting:Casting(memory:old))
    check(added.names["tess"] == 1 && added.profiles["tess"] == 1,"reserve saved voice variations across scans")
    let scene = Book("""
    “Ready?” Jake asked. “Let's go.”
    “Wait,” Carmen said.
    “Which road?” Talin asked.
    “The left,” Vale replied.
    Talin shook his head. Vale raised her hand.
    “Agreed,” Jake said.
    """)
    let legacy = SpeakerMemory(source:"voice-hints",folder:folder.appendingPathComponent("hints"))
    if !verify {
        legacy.store(["jake":1,"carmen":2],[:])
        legacy.choose(8,for:"Carmen")
    }
    let updated = Cast(scene.lines,casting:Casting(memory:legacy))
    check(updated.quotes.map(\.role) == [2,2,8,4,3,2],"recast legacy voices, preserve override, apply later prose to early turns")
    check(legacy.assignment("Carmen")?.slot == 1,"automatic voice remains available under override")
    let reversed = Cast(Book("“Hello,” Jake said as she opened the door.").lines)
    check(reversed.names["jake"] == 1,"narrative evidence outranks a name hint")
    let quoted = Cast(Book("“Talin shook his head,” Talin said.").lines)
    check(quoted.names["talin"] == 1,"ignore pronouns in dialogue")
    let crowd = Cast(Book(["Jake","Jacob","Richard","Arnold","Bertram"].map { "“Here,” \($0) said." }.joined(separator:"\n")).lines)
    check(Set(crowd.names.values) == [2,4,6,8] && crowd.profiles["bertram"] != 0,"prefer distinct matching voices then reuse with variation")
    let manualSource = "“Hello,” Mira said. “Look here.”\n“Where?” Owen asked.\n“Here,” Mira said."
    let manual = SpeakerMemory(source:manualSource,folder:folder.appendingPathComponent("choices"))
    let manualBook = Book(manualSource)
    func choices() -> [Int] { Cast(manualBook.lines,casting:Casting(memory:manual)).quotes.map(\.role) }
    if !verify {
        check(choices() == [1,1,2,1],"default choices")
        manual.choose(7,for:"Mira")
    }
    check(choices() == [7,7,2,7],"custom voice spans split and returning turns")
    if verify {
        manual.choose(nil,for:"Mira")
        check(choices() == [1,1,2,1],"restore automatic voice after relaunch")
    }
    let names = ["Mira","Owen","Lena","Theo","Hana","Felix","Nora","Sam","Iris","Ravi","Jules","Amara"]
    let open = names.map { "“I found the compass,” \($0) said." }.joined(separator:"\n")
    let close = names.reversed().map { "“Time to leave,” \($0) whispered." }.joined(separator:"\n")
    let gap = String(repeating:"A narrow road followed the river along the valley and disappeared around the bend.\n", count:800)
    let source = open+"\n"+gap+"Tess lifted the latch. “This one is open.”\n"+close
    if !verify {
        let seed = SpeakerMemory(source:source,folder:folder)
        check(!seed.loaded,"fresh source")
        seed.store(["mira":6],["mira":7])
        check(!seed.saveFailed,"nondefault assignment saved")
    }
    #if REOPEN_STANDALONE
    let book = Book(source), memory = SpeakerMemory(source:source,folder:folder)
    #else
    let session = Session()
    session.castFolder = folder
    session.load(source,name:verify ? "Renamed" : "Original")
    let book = session.book, memory = session.casting.memory
    #endif
    check(memory.loaded,"source fingerprint independent of title")
    let config = Casting(memory:memory)
    var cast = Cast(book.lines,casting:config)
    check(cast.quotes.count == 25 && cast.names.count >= 13,"twelve explicit speakers and one inferred candidate")
    let middle = cast.quotes[12]
    if !verify {
        check(middle.role == 0,"initial turn unresolved")
        // Deterministic stand-in for the model callback. --automatic exercises
        // the live on-device model separately, including this attribution.
        memory[middle.id] = "Tess"
        cast = Cast(book.lines,casting:config)
    }
    check(cast.quotes[12].inferred && cast.quotes[12].name == "Tess" && cast.quotes[12].role > 0,"inferred answer restored")
    let mapping = cast.quotes.map { q in
        [q.role,cast.profile(line:q.first,offset:q.startOffset)]
    }
    check(mapping.first == [6,7],"saved preset and profile take precedence")
    check(Array(mapping.prefix(12)) == Array(mapping.suffix(12).reversed()),"return after a long gap in reverse order")
    check(Set(mapping.prefix(8).map { $0[0] }).count == 8 && mapping[8..<12].allSatisfy { $0[1] > 0 },"late speakers receive delivery variants")
    for (i,q) in cast.quotes.enumerated() {
        let pos = Position(line:q.first,offset:q.startOffset)
        guard let segment = Segment.make(book.lines,from:pos,cast:cast),
              [segment.request.role,segment.request.profile ?? 0] == mapping[i] else {
            check(false,"seek request disagrees with assignment"); return
        }
    }
    check(!memory.saveFailed,"all seek requests use the assigned slot and profile")
    let file = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).first { $0.pathExtension == "json" }!
    let contents = try String(contentsOf:file,encoding:.utf8).lowercased()
    check(!((names+["Tess","compass","valley","original","renamed","wav"]).contains { contents.contains($0.lowercased()) }),"no fixture names, prose or audio in record")
    let changed = SpeakerMemory(source:source+"\nAnother page.",folder:folder)
    check(!changed.loaded && changed.assignment("Mira") == nil,"changed source isolated")
    if verify {
        let expected = try JSONDecoder().decode([[Int]].self,from:Data(contentsOf:baseline))
        check(mapping == expected,"cross-process comparison of all 25 assignments")
        let second = SpeakerMemory(source:source,folder:folder)
        memory["999-1"] = "Iris"
        second["999-2"] = "Ravi"
        let combined = SpeakerMemory(source:source,folder:folder)
        check(combined.answer("999-1",candidates:names) == "Iris" && combined.answer("999-2",candidates:names) == "Ravi","two windows preserve independent turns")
        try Data("broken JSON".utf8).write(to:file,options:.atomic)
        let corrupt = SpeakerMemory(source:source,folder:folder)
        check(!corrupt.loaded && corrupt.assignment("Mira") == nil,"corrupt record ignored")
        _ = Cast(book.lines,casting:Casting(memory:corrupt))
        check(SpeakerMemory(source:source,folder:folder).loaded,"corrupt cache rebuilt on next cast")
        let blocked = SpeakerMemory(source:source,folder:baseline)
        blocked.store(["mira":1],[:])
        check(blocked.saveFailed,"write failure surfaced")
    } else {
        try JSONEncoder().encode(mapping).write(to:baseline,options:.atomic)
        try run.uuidString.write(to:ticket,atomically:true,encoding:.utf8)
    }
}
