import Foundation
import CryptoKit

// Opt-in, local only. Use a large book and a recurring character with
// explicit dialogue tags near both ends. No book text or audio is written.
@MainActor func checkLongBook() throws {
    let args = CommandLine.arguments
    guard let option = args.firstIndex(of:"--long-book"), args.indices.contains(option+2) else {
        fatalError("Expected --long-book <file> <speaker>")
    }
    let url = URL(fileURLWithPath:args[option+1])
    let key = args[option+2].lowercased()
    let folder = URL(fileURLWithPath:"build/test-casts").appendingPathComponent(UUID().uuidString)
    func wait(_ seconds:Double,_ ready:()->Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !ready() && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
        precondition(ready(),"Timed out")
    }
    var baseline = [String:[Int]]()
    var digest = Data()
    for pass in 0...1 {
        let s = Session()
        s.castFolder = folder
        s.openFile(url)
        wait(120) { s.mode != "import" }
        let lines = s.book.lines
        precondition(s.book.words.count > 50000 && s.casting.memory.loaded == (pass == 1))
        let cast = Cast(lines,casting:s.casting)
        let named = cast.quotes.filter { $0.name?.lowercased() == key && !$0.inferred }
        // Check the source tag independently of the parser's speaker label.
        let tagged = named.filter { q in
            let suffix = lines[q.last].text.split(separator:" ").dropFirst(q.endOffset+1)
            let tag = normalized(suffix.joined(separator:" "))
            return tag.count >= 2 && tag[0] == key && ["asked","said","replied","answered","whispered"].contains(tag[1])
        }
        guard let first = tagged.first(where:{ normalized($0.text).count >= 3 }), let last = tagged.last else { fatalError("No matching tagged turns") }
        let slot = first.role
        let profile = cast.profile(line:first.first,offset:first.startOffset)
        print("BOOK pass",pass,"words",s.book.words.count,"lines",lines.count,"named turns",named.count,
              "verified tags",tagged.count,"range",first.first,last.first,"slot",slot,"profile",profile)
        precondition(first.first < lines.count/5 && last.first > lines.count*4/5 && slot != 0)
        for q in named {
            precondition(q.role == slot)
            for row in q.first...q.last {
                let offset = row == q.first ? q.startOffset : 0
                precondition(cast.role(line:row,offset:offset) == slot && cast.profile(line:row,offset:offset) == profile)
            }
        }
        let mapping = Dictionary(uniqueKeysWithValues:cast.names.map { ($0.key,[Int($0.value),cast.profiles[$0.key] ?? 0]) })
        if pass == 0 { baseline = mapping } else { precondition(mapping == baseline) }
        let longer = tagged.last { $0.id != last.id && $0.first > lines.count/2 && normalized($0.text).count >= 5 }
        let samples = [first,longer,last].compactMap { $0 }
        // Fresh worker per seek. Different sessions force disk restoration.
        for q in (pass == 0 ? samples : Array(samples.reversed())) {
            s.select(q.first)
            // A quote may begin after narration on the same line.
            if q.startOffset != 0 {
                s.cursor = s.book.starts[q.first]-1
                s.find(q.text)
                precondition(s.line == q.first)
            }
            let target = q.id == last.id ? 3 : 1
            var clips = [Rendered](), actual = [Int]()
            var overlap = 0, peak = 0.0, waits = 0
            let begin = Date()
            s.read()
            s.voice!.onClip = { clips.append($0) }
            s.voice!.onCue = { line,_,_ in
                precondition(s.line == line)
                if actual.count < clips.count { actual.append(line) }
            }
            s.voice!.onPrepared = { _,seconds,playing in
                if playing { overlap += 1 }
                peak = max(peak,seconds)
            }
            let onWait = s.voice!.onBuffering
            s.voice!.onBuffering = { p in waits += 1; onWait?(p) }
            wait(150) { actual.count >= target || s.mode != "voice" }
            s.stop()
            print("TURN",q.first,"voices",clips.map(\.voice),"seconds",Date().timeIntervalSince(begin),
                  "peak lead",peak,"prepared while playing",overlap,"waits",waits)
            precondition(actual.count >= target && actual.first == q.first)
            precondition(clips[0].voice.replacingOccurrences(of:"_",with:" ") == s.backend.voices[slot])
            if q.id == last.id {
                precondition(clips.contains { $0.voice == s.backend.voices[0] })
                let hash = Data(SHA256.hash(data:clips[0].wav))
                if pass == 0 { digest = hash } else { precondition(hash == digest) }
            }
        }
    }
    print("PASS full-book casting, distant tagged turns, exact late audio replay and reopen")
}
