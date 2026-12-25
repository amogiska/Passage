import Foundation

// Generated dialogue only. Pin deliberately nondefault slots to expose swaps.
// Each chunk is annotated independently of Cast, including the narrative tags.
@MainActor func checkResumeCases() async {
    let roles = ["Entity":7, "Jake":4, "Mira":6, "Owen":3, "Carmen":5]
    typealias Chunk = (Int,String)
    let reply = "“The place beyond the harbor where the river bends around the hills and the clocks count down the last moments before the morning tide arrives.”"
    let scenes:[(String,[[Chunk]])] = [
        ("follow-up with explicit reply",[
            [(4,"“Who has the map?”"), (0,"Jake asked.")],
            [(5,"“Me,”"), (0,"Carmen said.")],
            [(4,"“May I see it?”")],
            [(5,"“Here,”"), (0,"Carmen replied.")]
        ]),
        ("follow-up across scene break",[
            [(4,"“Who has the map?”"), (0,"Jake asked.")],
            [(5,"“Me,”"), (0,"Carmen said.")],
            [(0,"* * *")],
            [(0,"“May I see it?”")],
            [(5,"“Here,”"), (0,"Carmen replied.")]
        ]),
        ("follow-up with third speaker",[
            [(6,"“I need directions,”"), (0,"Mira said.")],
            [(4,"“Who has the map?”"), (0,"Jake asked.")],
            [(5,"“Me,”"), (0,"Carmen said.")],
            [(0,"“May I see it?”")],
            [(5,"“Here,”"), (0,"Carmen replied.")]
        ]),
        ("joined PDF self-introduction",[
            [(7,"“I am the entity responsible for this place.”"), (4,"“What place?”"), (0,"Jake asked.")],
            [(7,reply)],
            [(4,"“Why here?”"), (0,"Jake asked.")]
        ]),
        ("entity and untagged reply",[
            [(7,"“Welcome to the harbor,”"), (0,"the entity said.")],
            [(4,"“Which harbor?”"), (0,"Jake asked.")],
            [(7,reply)],
            [(4,"“Is that safe?”"), (0,"Jake asked.")]
        ]),
        ("unconfirmed echo at end of scene",[
            [(7,"“You must choose a harbor,”"), (0,"said the entity.")],
            [(4,"“Which harbor?”"), (0,"Jake asked.")],
            [(7,"“The harbor beyond the northern wall.”")]
        ]),
        ("anonymous crowd",[
            [(7,"“I went south,”"), (0,"said the entity.")],
            [(4,"“Where is the bridge?”"), (0,"Jake asked the crowd.")],
            [(0,"“The bridge is to the north.”")]
        ]),
        ("same paragraph departure",[
            [(7,"“I went south,”"), (0,"said the entity. The entity vanished forever.")],
            [(4,"“Where is the bridge?”"), (0,"Jake asked.")],
            [(0,"“The bridge is to the north.”")]
        ]),
        ("speaker departure",[
            [(7,"“I went south,”"), (0,"said the entity.")],
            [(0,"The entity vanished forever.")],
            [(4,"“Where is the bridge?”"), (0,"Jake asked.")],
            [(0,"“The bridge is to the north.”")]
        ]),
        ("named speaker outranks role",[
            [(4,"“I am the gatekeeper,”"), (0,"Jake said.")],
            [(0,"Mira replied,"), (6,"“I am the archivist.”")]
        ]),
        ("split and pronoun continuation",[
            [(6,"“I should go,”"), (0,"Mira said, looking at the clock."), (6,"“I promised to take the long road beside the tower and meet the others before midnight.”")],
            [(6,"“Take care,”"), (0,"she added.")],
            [(3,"“You too,”"), (0,"Owen replied.")]
        ]),
        ("detached attribution",[
            [(4,"“I found the only map left in the city and it was under the lantern all along.”")],
            [(0,"Jake whispered.")],
            [(3,"“You are joking,”"), (0,"Owen said.")]
        ]),
        ("ambiguous fragment",[
            [(0,"“Which direction?”"), (0,"The radio crackled.")],
            [(4,"“Wait,”"), (0,"Jake said.")],
            [(0,"“Are you sure?”")]
        ]),
        ("crowded conversation",[
            [(6,"“Is it here?”"), (0,"Mira asked.")],
            [(4,"“Yes,”"), (0,"Jake answered.")],
            [(0,"“Who can open it?”")],
            [(3,"“I can,”"), (0,"Owen said.")]
        ])
    ]
    var failures = 0
    for (label,paragraphs) in scenes {
        let source = paragraphs.map { $0.map { $0.1 }.joined(separator:" ") }.joined(separator:"\n")
        let book = Book(source)
        let expected = paragraphs.flatMap { $0 }.flatMap { role,text in
            text.split(separator:" ").map { _ in role }
        }
        let words = source.split(whereSeparator:\.isWhitespace)
        // Verify the entire utterance, not just its first word. Synthesis
        // must stop before a narrator tag or a second character on the line.
        func matches(_ utterance:Utterance, at index:Int) -> Bool {
            let spoken = utterance.text.split(separator:" ")
            let end = index + spoken.count
            return !spoken.isEmpty && end <= words.count &&
                words[index..<end].elementsEqual(spoken) &&
                expected[index..<end].allSatisfy { $0 == utterance.role } &&
                (utterance.profile ?? 0) == 0
        }
        func config() -> Casting {
            let c = Casting()
            for (name,slot) in roles { c.memory.choose(UInt8(slot),for:name) }
            return c
        }
        let original = config()
        var cast = Cast(book.lines,casting:original)
        await cast.resolve(from:Position(line:0),through:Position(line:book.lines.count),memory:original.memory)
        var token = 0, mismatches = 0, cold = 0
        for (line,row) in book.lines.enumerated() {
            // Rebuild as Narrator.start does, without warming prior turns.
            let fresh = config()
            var resumed = Cast(book.lines,casting:fresh)
            let start = Position(line:line)
            let preview = Segment.make(book.lines,from:start,cast:resumed)!
            await resumed.resolve(from:start,through:Position(line:preview.next.line,offset:preview.next.offset+1),memory:fresh.memory)
            let first = Segment.make(book.lines,from:start,cast:resumed)!
            // A punctuation-only scene divider has no audible cue of its own.
            let audible = book.lines.indices[line...].first { !normalized(book.lines[$0].text).isEmpty }
            if !matches(first.request,at:token) || first.marks.first?.line != audible {
                print("FAIL cold seek",label,"line",line,"expected",expected[token],"got",first.request.role)
                cold += 1
            }
            for offset in row.text.split(separator:" ").indices {
                let part = Segment.make(book.lines,from:Position(line:line,offset:offset),cast:cast)!
                if !matches(part.request,at:token) {
                    if mismatches == 0 { print("FAIL token",label,line,offset,"expected",expected[token],"got",part.request.role) }
                    mismatches += 1
                }
                token += 1
            }
        }
        precondition(token == expected.count)
        if mismatches + cold == 0 { print("PASS resume",label,token,"tokens",book.lines.count,"cold starts") }
        else { failures += 1 }
    }
    for divider in ["Chapter 2","* * *","— — —","Scene IV","⁂",""] {
        let lines = Book("“Here,” Mira said.\n“Fine,” Owen said.\n" + divider +
                         "\n“Wait.”\n“Next,” Owen said.").lines
        let c = Casting()
        c.memory.choose(6,for:"Mira")
        var scene = Cast(lines,casting:c)
        let target = scene.quotes[2]
        let start = Position(line:target.first)
        await scene.resolve(from:start,through:Position(line:lines.count),memory:c.memory)
        let expected = divider.isEmpty ? 6 : 0
        let cold = scene.role(line:target.first,offset:0)
        // An older saved guess must not bypass the scene boundary.
        c.memory[target.id] = "Mira"
        let reopened = Cast(lines,casting:c)
        if cold != expected || reopened.role(line:target.first,offset:0) != expected {
            print("FAIL scene",divider,cold,reopened.quotes[2].role)
            failures += 1
        } else { print("PASS scene",divider.isEmpty ? "continuous" : divider) }
    }
    // Pin visual wraps explicitly so font metrics cannot hide a split tag.
    let wrapped = [
        Line(text:"“You must choose a harbor,” the",indent:true),
        Line(text:"entity said.",indent:false),
        Line(text:"“Which harbor?” Jake",indent:true),
        Line(text:"asked.",indent:false),
        Line(text:"“The harbor beyond the",indent:true),
        Line(text:"northern wall.”",indent:false)
    ]
    let wrappedCast = Cast(wrapped)
    let voice = wrappedCast.role(line:0,offset:0)
    if voice > 0 && wrappedCast.quotes.map(\.name) == ["Entity","Jake","Entity"] &&
        wrappedCast.role(line:1,offset:0) == 0 && wrappedCast.role(line:3,offset:0) == 0 &&
        Segment.make(wrapped,from:Position(line:5),cast:wrappedCast)?.request.role == voice {
        print("PASS wrapped tags on both sides")
    } else {
        print("FAIL wrapped tags on both sides")
        failures += 1
    }
    // Naming a listener does not prove they replied. Accept abstaining,
    // but reject the unrelated previous speaker in these examples.
    for question in ["Jake asked Mira, “Where is the bridge?”",
                     "Jake asked the crowd, “Where is the bridge?”",
                     "“Where is the bridge?” Jake asked Mira.",
                     "“Where is the bridge, Mira?” Jake asked.",
                     "“Mira, where is the bridge?” Jake asked."] {
        let book = Book("“I went south,” said the entity.\n" + question + "\n“The bridge is to the north.”")
        let cast = Cast(book.lines)
        if cast.quotes.count != 3 || cast.quotes[0].name != "Entity" ||
            cast.quotes[1].name != "Jake" || ![nil,"Mira"].contains(cast.quotes[2].name) {
            print("FAIL addressee",question,cast.quotes.map { $0.name ?? "?" })
            failures += 1
        } else { print("PASS addressee",question) }
    }
    // No overrides. A role introduced after a crowded cast still needs
    // a distinct voice from the other participant in this exchange.
    let extras = ["Mara","Lena","Felix","Bram","Tess","Hana","Owen","Ravi","Nora","Leo"]
    let prologue = extras.map { "“Goodbye,” \($0) said." }.joined(separator:"\n")
    let gap = String(repeating:"The river widened as it approached the sea.\n",count:60)
    let ending = "“Try the harbor,” the entity said.\n“Which harbor?” Jake asked.\n“" +
        "The harbor beyond the wall.”"
    let late = Book(prologue+"\n"+gap+ending)
    let cast = Cast(late.lines)
    let tail = cast.quotes.suffix(3).map(\.role)
    if tail.count == 3 && tail[0] > 0 && tail[1] > 0 && tail[0] != tail[1] && tail[2] == tail[0] {
        print("PASS automatic distinct late voices",tail)
    } else {
        print("FAIL automatic distinct late voices",tail)
        failures += 1
    }
    if failures > 0 { print("FAILED resume scenes",failures); exit(1) }
}

#if RESUME_STANDALONE
@main struct ResumeChecks {
    static func main() async { await checkResumeCases() }
}
#endif
