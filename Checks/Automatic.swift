import Foundation

@MainActor func checkAutomatic() {
    var finished = false
    let begin = Date()
    Task { @MainActor in
        let extra:[AttributionCase] = [
            .init("solo","Tess lowered the lantern. “This way.”","This way","Tess"),
            .init("role reversal","Tess asked Bram to leave. “All right,” he replied.","All right","Bram"),
            .init("two actors","Tess and Bram looked up. “Here!”","Here","Unknown"),
            .init("address only","“Bram, come back!”","come back","Unknown"),
            .init("silence","Bram remained silent. “All clear!”","All clear","Unknown"),
            .init("radio","Tess switched on the radio. “Here is the news.”","news","Unknown"),
            .init("response","“Which way?” Tess asked.\n“Left.” Bram pointed west.","Left","Bram"),
            .init("unmarked","“Which way?” Tess asked.\n“Left.”","Left","Unknown"),
            .init("paired","Tess opened the box. “Look!” “It's empty!”","empty","Tess")
        ]
        var resolved = 0, wrong = 0, unknown = 0, added = 0
        for item in examples + challenge + extra {
            let b = Book(item.scene)
            let config = Casting()
            var cast = Cast(b.lines,casting:config)
            let start = Date()
            await cast.resolve(from:Position(line:0),through:Position(line:b.lines.count),memory:config.memory)
            guard let q = cast.quotes.first(where:{$0.text.contains(item.target)}) else { fatalError(item.id) }
            let actual = q.name ?? "Unknown"
            // Quinn is a real third speaker in the expanded cast.
            let expected = item.id == "third" ? "Quinn" : item.expected
            print("AUTO",item.id,expected,actual,q.inferred ? "model" : "base",q.role,Date().timeIntervalSince(start))
            if extra.contains(where:{$0.id == item.id}) {
                if expected == actual { added += 1 }
            } else {
                if actual == expected { if actual == "Unknown" { unknown += 1 } else { resolved += 1 } }
                else if actual != "Unknown" { wrong += 1 }
            }
            let replay = Cast(b.lines,casting:config)
            precondition(replay.quotes.map(\.role) == cast.quotes.map(\.role))
        }
        print("TOTAL",resolved,wrong,unknown,"additional",added)
        precondition(wrong == 0 && resolved == 23 && unknown == 5 && added == extra.count)
        let exchanges:[(String,[Int])] = [
            ("“Hi,” Tess said.\n“Hello,” Bram replied.\n“Can I come in?”\n“Of course.”\n“Thanks.”\n“Shut the door,” Bram said.",[1,2,1,2,1,2]),
            ("“Wait,” Bram said.\nHe turned to Tess and asked, “Do you have it?”\n“Yes,” Tess said.",[1,1,2]),
            ("“Hello,” Tess said.\n“Hello,” Bram said.\n“Where are we?”\n“Ready?” Lena asked.",[1,2,0,3]),
            ("“Hello,” Tess said.\n“Hi,” Bram said.\n“Left?”\n“Right,” Tess said.",[1,2,0,1])
        ]
        for (text,want) in exchanges {
            let source = Book(text), cfg = Casting()
            var cast = Cast(source.lines,casting:cfg)
            await cast.resolve(from:Position(line:0),through:Position(line:source.lines.count),memory:cfg.memory)
            let got = cast.quotes.map(\.role)
            print("EXCHANGE",got,"expected",want)
            precondition(got == want)
        }
        let dialogue = "“I left it at home,” Bram said.\n“Where is your key?” Tess asked.\n“In my coat pocket.”\n“Could you fetch it?” Tess asked."
        let filler = Array(repeating:"Tess lifted the map. “Nearly there.”\nThe winding trail led across the dark hillside and into a forest of ancient oaks.",count:2500).joined(separator:"\n")
        let large = Book(dialogue+"\n"+filler+"\nBram opened the gate. “Come inside.”\nTess lowered the lantern. “This way.”")
        let config = Casting()
        let timing = Date()
        var index = Cast(large.lines,casting:config)
        print("BOOK",large.words.count,index.quotes.count,"index time",Date().timeIntervalSince(timing))
        await index.resolve(from:Position(line:0),through:Position(line:4),memory:config.memory)
        print("ALTERNATION",index.quotes[2].name ?? "Unknown")
        let ending = index.quotes.suffix(2).first!.first
        await index.resolve(from:Position(line:ending),through:Position(line:large.lines.count),memory:config.memory)
        print("RETURN",index.quotes.suffix(2).map{$0.name ?? "Unknown"})
        precondition(index.quotes.suffix(2).map(\.role) == [1,2])
        precondition(config.memory[index.quotes[100].id] == nil)
        let replay = Cast(large.lines,casting:config)
        precondition(replay.quotes.map(\.role) == index.quotes.map(\.role))
        print("PASS seek, session replay and returning characters")
        finished = true
    }
    while !finished && Date().timeIntervalSince(begin) < 120 {
        RunLoop.main.run(until:Date().addingTimeInterval(0.05))
    }
    precondition(finished)
}
