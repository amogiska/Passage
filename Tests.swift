import SwiftUI
import AVFoundation

@MainActor func tests() throws {
    setbuf(stdout,nil)
    if CommandLine.arguments.contains("--long-book") { try checkLongBook(); return }
    if CommandLine.arguments.contains("--buffer-worker") { try runBufferWorker(); return }
    if CommandLine.arguments.contains("--buffer") { checkBuffer(); return }
    func check(_ ok:Bool,_ label:String) {
        guard ok else { print("FAILED",label); exit(1) }
        print("PASS",label)
    }
    if CommandLine.arguments.contains("--resume-play") { checkResumePlayback(); return }
    if CommandLine.arguments.contains("--jake") { try checkJake(); return }
    if CommandLine.arguments.contains("--engines") { try checkEngines(); return }
    if CommandLine.arguments.contains("--reopen") { try checkReopen(); return }
    if CommandLine.arguments.contains("--file-play") { try checkFilePlayback(); return }
    let meeting = "Mira, who had been quiet for the entire meeting, suddenly spoke up with a suggestion. “What about the train?”\n“Too late,” Tess said.\n“Why?” Owen also questioned."
    let meetingCast = Cast(Book(meeting).lines)
    let rows = CastEntry.entries(meetingCast)
    check(rows.count == 3 && rows.allSatisfy { row in
        meetingCast.quotes.contains { $0.name == row.name && VoiceRuntime.backend.voices[$0.role] == row.voice && $0.role != 0 }
    }, "voice settings match the assigned cast")
    let saved = Casting()
    let ambiguous = Book("“Hello,” Tess said.\n“Hello,” Bram said.\n“Which way?”\n“Here,” Lena asked.")
    let initial = Cast(ambiguous.lines,casting:saved)
    saved.memory[initial.quotes[2].id] = "Tess"
    check(Cast(ambiguous.lines,casting:saved).quotes.map(\.role) == [1,2,1,3],"saved turn retained in three-party scene")
    if CommandLine.arguments.contains("--voice-panel") {
        _ = NSApplication.shared
        let demo = Session()
        demo.load(meeting,name:"The last departure")
        let host = NSHostingView(rootView:VoiceSettings(session:demo))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:560,height:510),styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView = host
        window.orderBack(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(1))
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/voices-panel.png"))
        window.orderOut(nil)
        return
    }
    let content = try readBook(URL(fileURLWithPath:"build/test.epub"))
    check(normalized(content)==["first","best","second"],"EPUB spine order, percent escapes, entities")
    let page = try html(Data("<nav>skip</nav><main>Hello <b>world</b><script>skip</script></main>".utf8))
    check(normalized(page)==["hello","world"],"website content")
    let s = Session()
    s.load(sample,name:"The harbor")
    let layout = Spread(CGSize(width:1200,height:112))
    check(layout.rows == 2 && layout.columns == 2,"two-column layout")
    let b = s.book
    for n in 1...7 {
        let target = b.starts[n]
        s.follow(b.words[0...target].joined(separator:" "))
        check(s.line==n && layout.first(s.line)==(n/4)*4,"speech through first word of line \(n+1)")
    }
    s.follow("pasta purple peanut spaghetti")
    check(s.line==7,"hold on unrelated audio")
    s.follow("the station clock began to strike")
    check(s.line >= b.lines.count-2,"jump across book")
    s.follow("at six in the morning the lost lamp on the pier went out")
    check(s.line <= 2,"reacquire with a misheard word")
    s.find("the station clock")
    check(s.line >= b.lines.count-2,"phrase search")
    s.find("at SIX in the morning")
    check(s.line == 0,"search wraps to beginning")
    let repeated = Book(String(repeating:"green fields and silver skies ",count:40))
    check(repeated.match("green fields and silver skies",near:0)==nil,"ambiguous phrase")
    if CommandLine.arguments.contains("--render") {
        _ = NSApplication.shared
        s.select(2)
        let view = Pages(s:s,layout:Spread(CGSize(width:1200,height:344))).padding(36).background(.black)
        let renderer = ImageRenderer(content:view)
        guard let cg = renderer.cgImage else { throw ImportError.invalid }
        try NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/preview.png"))
    }
    let expected = ["The harbor fell silent.","Who is there?","Run for the hills!","She whispered softly.","The moon rose again."]
    for file in ["story.pdf","blog.html","blog.webarchive"] {
        let source = try readBook(URL(fileURLWithPath:"Fixtures/"+file))
        s.load(source,name:file)
        check(s.book.lines.map(\.text) == expected,"clean text and order · "+file)
        for i in expected.indices {
            s.follow(expected.prefix(i+1).joined(separator:" "))
            check(s.line == i && layout.first(s.line)==(i/4)*4,"\(file) speech line \(i)")
        }
    }
    let scan = try readBook(URL(fileURLWithPath:"Fixtures/scan.pdf"))
    check(normalized(scan)==normalized("A bright star above the harbor."),"local OCR")
    let plan = Segment.make(b.lines,from:Position(line:1))!
    check(plan.request.text.contains("slipped it into her coat.") && plan.marks.count == 2,"no break at sample wrap")
    check(Delivery.infer("“Go now!”",following:"she whispered.") == .soft,"look ahead to dialogue attribution")
    let tagged = Book("[whispers] Please come closer.")
    let soft = Segment.make(tagged.lines,from:Position(line:0))!
    check(soft.request.text == "Please come closer." && soft.delivery == .soft,"silent tag")
    let styles = expected.map { Delivery.infer($0,following:"") }
    check(styles == [.neutral,.curious,.urgent,.soft,.neutral],"delivery choices")
    let casting = Casting()
    let continuity:[(String,[Int])] = [
        ("“Wait,” Mira said. “Until morning.”",[1,1]),
        ("“Ready?” Mira asked. “We should go.”",[1,1]),
        ("“Wait.” “Until morning,” Mira said.",[1,1]),
        ("“Wait.”\nMira said.",[1]),
        ("“Wait.” The voice at the door belonged to Mira.",[1]),
        ("“Wait.” It was Mira who spoke.",[1]),
        ("“Wait.” Silence fell. Mira whispered.",[1]),
        ("“Wait,” Mira continued.\n“Until morning.”",[1,1]),
        ("“Wait.\n“Until morning,” Owen said.",[2]),
        ("“Wait,” Mira said. “Until morning,” she added.",[1,1]),
        ("“Wait,” Mira said.\n“Why?” Owen asked.",[1,2]),
        ("“Wait,” Mira said.\n“Why?”",[1,0]),
        ("Mira whispered, “Not yet.” Owen replied, “Now.”",[1,2]),
        ("“Wait,” Mira said.\n“Until morning,” she added.",[1,1]),
        ("“Wait.”\nMira said. “Until morning.”",[1,1]),
        ("“Wait.” Then Mira whispered.",[1]),
        ("Mira said, “Wait.” The room fell silent. Owen replied.",[1]),
        ("“Wait.”\nOwen replied, “Why?”",[0,2]),
        ("“Ready?” Mira asked. “Yes,” he replied.",[1,0]),
        ("“Wait.” said.",[0])
    ]
    for (scene,expected) in continuity {
        check(Cast(Book(scene).lines,casting:casting).quotes.map { $0.name == "Mira" ? 1 : $0.name == "Owen" ? 2 : 0 } == expected,scene)
    }
    let people = ["Mira","Owen","Lena","Theo","Hana","Felix","Nora","Sam","Iris","Ravi"]
    let play = (people + people.reversed()).map { "“I have the key,” \($0) said." }.joined(separator:"\n")
    let returns = Cast(Book(play).lines).quotes.map(\.role)
    check(returns.count == 20 && Set(returns.prefix(8)).count == 8 && returns == Array(returns.reversed()),"ten returning characters")
    let changing = Book(people.prefix(8).map { "“Hello,” \($0) said." }.joined(separator:"\n") + "\nChapter 2\n“Hello,” Mira said.\n“Hello,” Iris said.\n“Hello,” Mira said.\n“Hello,” Iris said.")
    let ensemble = Cast(changing.lines,casting:Casting())
    let late = ensemble.quotes.suffix(4).map(\.role)
    check(late[0] != late[1] && late[0] == late[2] && late[1] == late[3],"new speaker avoids adjacent returning voice")
    let lastQuote = ensemble.quotes.last!
    let turn = Segment.make(changing.lines,from:Position(line:lastQuote.first),cast:ensemble)
    check((turn?.request.profile ?? 0) > 0 && turn?.role == late[1],"voice reuse carries a character delivery instruction")
    check(changing.chapterStart(2) != nil && changing.chapterStart(20) == nil,"chapter start for one-click play")
    var hits = 0, wrong = 0, abstain = 0, rejected = 0
    for item in examples + challenge {
        let index = Cast(Book(item.scene).lines,casting:casting)
        let match = index.quotes.first(where:{$0.text.contains(item.target)})?.name
        let actual = match == "Mira" || match == "Owen" ? match! : "Unknown"
        let role = actual == "Unknown" ? 0 : 1
        print("CASE",item.id,"expected",item.expected,"actual",actual)
        if actual == item.expected {
            if actual == "Unknown" { rejected += 1 } else { hits += 1 }
        } else if role == 0 { abstain += 1 }
        else { wrong += 1 }
    }
    print("RULES",hits,"correct names",wrong,"wrong",abstain,"abstain",rejected,"correct unknown")
    check(wrong == 0 && hits >= 12,"named speaker precision on fixed scenes")
    let tricky = Book("“Who?” Mira asked. “You!” Owen replied.")
    let baseCast = Cast(tricky.lines,casting:casting)
    check(baseCast.quotes.map(\.role) == [1,2],"two voices on one line")
    let long = "“The old fisherman stood quietly beside the wooden railing watching the distant lights of a passing ship as the moon rose above the harbor and the morning breeze gently stirred the leaves of the trees beyond the empty station where the passengers had gathered to watch the first ferry of the morning disappear into a bank of mist,” Owen said."
    let wrapBook = Book(long)
    let longCast = Cast(wrapBook.lines,casting:casting)
    check(longCast.quotes.first?.role == 1 && longCast.role(line:3,offset:0) == 1,"seek into wrapped quote")
    let scene = try String(contentsOfFile:"Fixtures/dialogue.txt",encoding:.utf8)
    let sceneLines = Book(scene).lines
    let named = Cast(sceneLines,casting:casting)
    check(named.quotes.map(\.role) == [1,2,1,2,2],"recurring characters and interruption")
    var pointer = Position(line:0), script = [String]()
    while let part = Segment.make(sceneLines,from:pointer,cast:named) {
        script.append(part.request.text)
        if part.request.text.contains("Did you hear") { check(part.delivery == .soft,"whisper after dialogue") }
        if part.request.text.contains("Get away") { check(part.delivery == .urgent,"shout before dialogue") }
        if part.request.text.contains("Only the wind") { check(part.delivery == .neutral,"no direction leak from next paragraph") }
        print("TURN",part.role,part.delivery.rawValue,part.request.text)
        pointer = part.next
        check(script.count < 20,"planner advances")
    }
    check(normalized(script.joined(separator:" ")) == normalized(scene),"no dropped or duplicated words")
    if CommandLine.arguments.contains("--automatic") { checkAutomatic() }
    if CommandLine.arguments.contains("--speed") {
        do {
            let session = Session()
            session.load(long+"\nThe last boat sailed away.",name:"Speed")
            session.speedStep = 10
            session.read()
            var changeTime = 0.0, changePosition = 0.0, maximumLag = 0.0
            var seen = [Int](), speeds = [Float](), elapsed = [Double]()
            let spread = Spread(CGSize(width:800,height:144))
            var pages = [Int]()
            let reader = session.voice!
            let output = "build/" + session.backend.id
            var clipNumber = 0, targets = [Double]()
            reader.onClip = { clip in
                clipNumber += 1
                if clipNumber == 1 {
                    try! clip.wav.write(to:URL(fileURLWithPath:output+"-long.wav"))
                    try! session.book.lines.dropLast().map(\.text).joined(separator:"\n").write(toFile:"build/long.txt",atomically:true,encoding:.utf8)
                }
            }
            reader.onCue = { [weak reader] i,target,actual in
                if clipNumber == 1 { targets.append(target) }
                precondition(session.line == i && session.cursor == session.book.starts[i])
                let page = spread.first(session.line)
                if pages.last != page { pages.append(page) }
                let now = ProcessInfo.processInfo.systemUptime
                if seen.last != i { seen.append(i) }
                maximumLag = max(maximumLag,abs(actual-target))
                if target == 0 { speeds.append(reader?.currentRate ?? -1) }
                if i == 1 {
                    for n in 10...20 {
                        session.speedStep = n
                        check(session.speedLabel == "\(n / 10).\(n % 10)×" &&
                              abs((reader?.currentRate ?? 0)-Float(n)/10) < 0.001,"rate step \(n)")
                    }
                }
                if i == 1 { changeTime = now; changePosition = actual }
                if i > 1 && target > 0 && changeTime > 0.0 {
                    elapsed.append((actual-changePosition)/(now-changeTime))
                }
                print("SPEED",session.backend.title,i,target,actual,reader?.currentRate ?? -1)
            }
            let limit = Date().addingTimeInterval(90)
            while session.mode == "voice" && Date() < limit { RunLoop.main.run(until:Date().addingTimeInterval(0.02)) }
            try JSONEncoder().encode(targets).write(to:URL(fileURLWithPath:output+"-cues.json"))
            print("MEASURED",session.backend.title,speeds,elapsed,"lag",maximumLag)
            check(session.status == "End of text" && seen == Array(session.book.lines.indices),"all lines and spread at speed")
            check(pages == Array(stride(from:0,to:session.book.lines.count,by:spread.capacity)) && pages.count > 1,"visible spread follows player")
            check(speeds.count >= 2 && speeds.dropFirst().allSatisfy { $0 == 2 },"speed sticks across clips")
            check(!elapsed.isEmpty && abs(elapsed.last!-2)<0.12 && maximumLag < 0.16,"media time tracks 2×")
            session.speedStep = 10
            check(session.speedLabel == "1.0×","reset speed")
        }
    }
    if CommandLine.arguments.contains("--auto-play") || CommandLine.arguments.contains("--scene") || CommandLine.arguments.contains("--continuity") {
        let splitScene = "“Wait,” Mira said. “Until morning.”\n“Why?” Owen asked.\n“It's safer.”\nMira whispered.\n“Let's go,” Lena replied."
        var runs = [(String,String)]()
        if CommandLine.arguments.contains("--auto-play") { runs.append(("inferred","Mira lifted the latch. “This one is open.”\n“Who has the map?” Mira asked.\n“I do.” Owen held it up.\nMira stood alone. She whispered, “Nobody came.”")) }
        if CommandLine.arguments.contains("--continuity") { runs += [("continuity",splitScene),("meeting",meeting)] }
        if CommandLine.arguments.contains("--scene") { runs += [("kokoro",scene),("qturn",long)] }
        for (name,text) in runs {
            let book = Book(text), config = Casting()
            var seen = [Int](), result = "", clips = 0, lag = 0.0
            let reader = Narrator(book.lines,casting:config,update:{ i,_,_ in
                if seen.last != i { seen.append(i) }
            },finish:{ result = $0 })
            var voices = [String]()
            let begin = Date()
            var previousEnd:Date?
            reader.onClip = { rendered in
                let now = Date()
                let length = (try? AVAudioPlayer(data:rendered.wav).duration) ?? 0
                print("AUDIO",name,rendered.voice,"attempt",rendered.attempt ?? -1,"gap",now.timeIntervalSince(previousEnd ?? begin),"duration",length)
                previousEnd = now.addingTimeInterval(length)
                voices.append(rendered.voice.replacingOccurrences(of:"_",with:" "))
                clips += 1
                try! rendered.wav.write(to:URL(fileURLWithPath:"build/\(name)-\(clips).wav"))
            }
            reader.onCue = { i,target,actual in
                print("CUE",name,i,target,actual)
                lag = max(lag,abs(actual-target))
            }
            try reader.start(0)
            let limit = Date().addingTimeInterval(120)
            while result.isEmpty && Date() < limit { RunLoop.main.run(until:Date().addingTimeInterval(0.025)) }
            reader.stop()
            print("SCENE",name,"clips",clips,"maxTimeError",lag)
            check(seen == Array(book.lines.indices) && result == "End of text","cue order and end · "+name)
            check(lag < 0.15,"cue clock · "+name)
            if name == "inferred" {
                check(voices == [0, 1, 1, 0, 2, 0, 0, 0, 1].map { VoiceRuntime.backend.voices[$0] },"unassisted cast and return after reply")
            }
            if name == "continuity" {
                check(voices == [1, 0, 1, 2, 0, 1, 0, 3, 0].map { VoiceRuntime.backend.voices[$0] },"split, reply, detached attribution and third character")
            }
            if name == "meeting" { check(voices == [0, 1, 2, 0, 3, 0].map { VoiceRuntime.backend.voices[$0] },"long introduction, narrator and modified dialogue tags") }
            if name == "kokoro" { check(voices == [0, 1, 0, 2, 0, 0, 1, 0, 2, 0, 2].map { VoiceRuntime.backend.voices[$0] },"Cast across eleven turns") }
            if name == "qturn" { check(clips == 2 && seen.count > 4,"one long quote then attribution across spread") }
        }
    }
}
