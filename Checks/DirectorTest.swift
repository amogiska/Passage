import Foundation

@main struct DirectorCheck {
    static func main() async throws {
        let start = Position(line:0)
        let lines = [Line(text:"“You made it",indent:true), Line(text:"home,” Mara said, smiling with delight.",indent:false)]
        let segment = Segment.make(lines,from:start,cast:Cast(lines))!
        precondition(segment.role > 0 && segment.marks.count == 2)
        let scene = Director.scene(segment,lines:lines,from:start)!
        precondition(scene.contains("After: Mara said, smiling with delight."))
        for tone in Delivery.allCases {
            let changed = Director.applying(tone,to:segment)
            precondition(changed.request.tone == tone.rawValue && changed.delivery == tone)
            precondition(changed.request.text == segment.request.text && changed.request.role == segment.request.role)
            precondition(changed.request.profile == segment.request.profile && changed.request.tailMS == segment.request.tailMS)
            precondition(changed.next.line == segment.next.line && changed.next.offset == segment.next.offset)
            precondition(changed.count == segment.count && changed.marks.elementsEqual(segment.marks,by:==))
        }
        for tag in Array(Delivery.tags.keys) + [""] {
            let body = [Line(text:tag+" I need to know where you were!",indent:true)]
            precondition(Director.scene(Segment.make(body,from:start)!,lines:body,from:start) == nil)
        }
        print("PASS wrapped lookahead, six delivery choices, stable cast, cues and explicit tags")
        guard CommandLine.arguments.contains("--live"), #available(macOS 26,*), Advisor.available else {
            print("SKIP local LLM (requires --live and available FoundationModels)")
            return
        }
        let scenes:[(String,Delivery)] = [
            (scene,.bright),
            ("Before: The baby was finally asleep.\nTarget (character): We should go,\nAfter: Mara said so quietly that Owen barely heard her.",.soft),
            ("Before: The bridge was collapsing.\nTarget (character): Run for your lives,\nAfter: Owen bellowed in alarm.",.urgent),
            ("Before: At her brother's funeral, Mara wiped away a tear.\nTarget (character): I miss him,\nAfter: she said, her voice breaking.",.somber),
            ("Before: Something glittered under the water.\nTarget (character): I wonder what that could be,\nAfter: Owen said, intrigued.",.curious),
            ("Before: The bus arrived at noon.\nTarget (narrator): It stopped outside the library and the passengers got off.\nAfter: The driver checked his schedule.",.neutral)
        ]
        var hits = 0
        for engine in ["kokoro","qwen","fish","breeze"] {
            for (excerpt,wanted) in scenes {
                let begin = Date()
                do {
                    let tone = try await Director.classify(excerpt,backend:engine)
                    if tone == wanted { hits += 1 }
                    print("LIVE",engine,tone.rawValue,"expected",wanted.rawValue,Date().timeIntervalSince(begin))
                } catch {
                    print("FAIL local model unavailable for",engine,"run outside sandbox",error.localizedDescription)
                    exit(1)
                }
            }
        }
        let result = await Director.direct(segment,lines:lines,from:start,backend:"kokoro")
        print("LIVE wrapped segment",result.request.tone,"expected bright")
        print("LIVE tone agreement",hits,"of",scenes.count*4)
        guard hits == scenes.count*4, result.request.tone == "bright" else { exit(1) }
        if CommandLine.arguments.contains("--cast") { await checkCast() }
    }
}

extension DirectorCheck {
    // Test the reader's real automatic speaker path and role mapping. These
    // checks stop at the Kokoro request so they need no audio hardware.
    static func checkCast() async {
        let extra:[AttributionCase] = [
            .init("split inferred","Carmen lifted the lantern. “Watch,” she said, “it changes color.”","changes color","Carmen"),
            .init("delayed","“I am staying.” The voice at the door belonged to Carmen.","I am staying","Carmen"),
            .init("continued","“Wait,” Jake said, a bit uncertain. “I have an idea.”","an idea","Jake"),
            .init("introduction","Arnold, who had been in the hall all afternoon, suddenly spoke up with a suggestion. “Why not try the gate?”","try the gate","Arnold"),
            .init("two speakers","“Who has the map?” Jake asked.\n“Me,” Carmen said.\n“May I see it?”\n“Here,” Carmen replied.","May I see","Jake"),
            .init("new speaker","“Who has the map?” Jake asked.\n“Me,” Carmen said.\n“May I see it?”\n“Here,” Arnold replied.","May I see","Unknown"),
            .init("ambiguous action","Carmen and Lena both smiled. “Ready.”","Ready","Unknown"),
            .init("third party","Carmen listened to the radio. “Time to go.”","Time to go","Unknown"),
            .init("pronoun reversal","Carmen asked Jake to wait. “All right,” he replied.","All right","Jake"),
            .init("spoken request","“Jake, open the door,” Carmen said. “Don't wait.”","Don't wait","Carmen"),
            .init("cross-paragraph reply","“Ready?” Jake asked.\n“Almost.”","Almost","Unknown"),
            .init("cross-paragraph tag","“Stay here.”\nCarmen said. “I will be back.”","Stay here","Carmen"),
            .init("split action","Carmen raised a hand. “Look.” “The gate is open.”","gate is open","Carmen"),
            .init("coordinated subject","Carmen watched Jake turn and said, “You are early.”","You are early","Carmen"),
            .init("intonation","“Are you certain?” Carmen also questioned.","Are you certain","Carmen"),
        ]
        var misses = 0, inferred = 0, abstained = 0, wrong = 0
        let cases = examples + challenge + extra
        for item in cases {
            let book = Book(item.scene), cfg = Casting()
            var cast = Cast(book.lines,casting:cfg)
            await cast.resolve(from:Position(line:0),through:Position(line:book.lines.count),memory:cfg.memory)
            guard let q = cast.quotes.first(where:{$0.text.contains(item.target)}) else { fatalError(item.id) }
            let expected = item.id == "third" ? "Quinn" : item.expected
            let got = q.name ?? "Unknown"
            let pos = Position(line:q.first,offset:q.startOffset)
            let turn = Segment.make(book.lines,from:pos,cast:cast)!
            precondition(turn.request.role == q.role && (q.role == 0) == (q.name == nil))
            if q.inferred { inferred += 1 }
            if q.name == nil { abstained += 1 }
            if got != expected {
                misses += 1
                if got != "Unknown" { wrong += 1 }
            }
            print(got == expected ? "PASS" : "MISS",item.id,expected,got,q.inferred ? "inferred" : "base",KokoroCast.names[q.role])
            let replay = Cast(book.lines,casting:cfg)
            precondition(replay.quotes.map(\.role) == cast.quotes.map(\.role))
        }
        print("Kokoro cast",cases.count,"cases,",misses,"misses,",inferred,"inferred,",abstained,"unresolved")
        // An uncertain voice is safer than inventing a speaker. Track incomplete
        // coverage separately and fail any wrong voice or degraded baseline.
        if wrong > 0 || misses > 1 { exit(1) }
    }
}
