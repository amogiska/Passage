import Foundation
import CryptoKit

struct Quotation:Identifiable {
    let id:String
    let first:Int, last:Int
    let startOffset:Int, endOffset:Int
    let text:String
    var name:String?
    var role:Int
    var continuesTurn = false
    var inferred = false
    func context(_ lines:[Line]) -> String {
        let lo = max(0,first-5), hi = min(lines.count,last+4)
        return lines[lo..<hi].map { ($0.indent ? "\n":" ") + $0.text }.joined()
    }
}

// All four cast tables alternate feminine and masculine character voices.
// This is a performance preference, independent of speaker attribution.
private struct VoiceHints {
    private var votes = [String:[Int:Int]]()
    private static let actions:Set<String> = [
        "shook","raised","lowered","nodded","tilted","turned","closed","opened",
        "crossed","rubbed","lifted","cleared","shrugged","blinked","scratched","bowed"
    ]
    private static let tags:Set<String> = [
        "said","asked","replied","answered","whispered","added","muttered","continued",
        "shouted","called","explained","yelled","laughed","sighed","smiled","nodded"
    ]
    mutating func observe(_ prose:ArraySlice<Substring>) {
        // Never count quoted references, or link across dialogue boundaries.
        for i in prose.indices where prose[i].first?.isUppercase == true {
            func word(_ delta:Int) -> String {
                guard prose.indices.contains(i+delta) else { return "" }
                return prose[i+delta].trimmingCharacters(in:.punctuationCharacters).lowercased()
            }
            let key = word(0)
            if i > prose.startIndex {
                switch prose[i-1].lowercased() {
                case "mr.","sir","lord","king","prince": votes[key,default:[:]][0,default:0] += 3
                case "mrs.","ms.","lady","queen","princess": votes[key,default:[:]][1,default:0] += 3
                default: break
                }
            }
            let verb = word(1)
            if Self.actions.contains(verb), ["his","her"].contains(word(2)),
               ["head","eyes","arms","brow","hand","hands","voice","shoulders","throat","eyebrow","chin"].contains(word(3)) {
                votes[key,default:[:]][word(2) == "his" ? 0 : 1,default:0] += 2
            }
            if Self.tags.contains(verb) {
                let link = word(2)
                let subject = ["as","while","before","when"].contains(link) ? word(3) :
                    (prose[i+1].hasSuffix(".") ? link : "")
                if subject == "he" || subject == "she" {
                    votes[key,default:[:]][subject == "he" ? 0 : 1,default:0] += 2
                }
            }
        }
    }
    func slots(_ key:String) -> [Int] {
        let evidence = votes[key] ?? [:]
        let balance = (evidence[0] ?? 0) - (evidence[1] ?? 0)
        if balance >= 2 { return [2,4,6,8] }
        if balance <= -2 { return [1,3,5,7] }
        // Only a weak fallback for sparse scenes. Conflicting cues stay open.
        if evidence.isEmpty {
            switch key {
            case "jake","jacob","richard","bertram","arnold","william","james","john","david","michael","peter","thomas","robert","henry","daniel","george","edward": return [2,4,6,8]
            case "miranda","carmen","caroline","joanna","elizabeth","sarah","mary","anna","jane","alice","emily","sophia","julia","emma","charlotte": return [1,3,5,7]
            default: break
            }
        }
        return Array(1...8)
    }
}

// Resolve attribution and connected speech before assigning voices.
// Identify repeated quotations by occurrence, independently of PDF line breaks.
struct Cast {
    private var roles = [[UInt8]]()
    private var deliveries = [[Delivery?]]()
    func delivery(line:Int,offset:Int) -> Delivery? {
        guard deliveries.indices.contains(line), deliveries[line].indices.contains(offset) else { return nil }
        return deliveries[line][offset]
    }
    private(set) var quotes = [Quotation]()
    private(set) var names:[String:UInt8]
    func role(line:Int,offset:Int) -> Int {
        guard roles.indices.contains(line), roles[line].indices.contains(offset) else { return 0 }
        return Int(roles[line][offset])
    }
    private struct Span {
        var first:Int, last:Int
        var name:String?
        var cue:Delivery?
        var attributedAfter:Bool
        var link = false
    }

    private static func opens(_ s:Substring) -> Bool { s.hasPrefix("“") || s.hasPrefix("\"") }
    private static func closes(_ s:Substring) -> Bool { s.hasSuffix("”") || s.hasSuffix("\"") }
    private static let titles:Set<String> = ["captain","doctor","sir","lady","mr","mrs","ms","dr","prof"]
    private static func ends(_ s:Substring) -> Bool {
        if s.last == "." && titles.contains(s.dropLast().lowercased()) { return false }
        return s.last.map { ".!?…".contains($0) } ?? false
    }
    private static func tagToken(_ word:Substring) -> String {
        word.trimmingCharacters(in:.punctuationCharacters).replacingOccurrences(of:"'",with:"’")
    }

    // A new paragraph with a repeated opening mark and no preceding
    // closing mark is the conventional form for extended direct speech.
    private static func paragraphEnd(_ lines:[Line],_ start:Int) -> Int {
        var end = start+1
        while end < lines.count && !lines[end].indent { end += 1 }
        return end
    }

    init(_ lines:[Line],casting:Casting = Casting()) {
        names = [:]
        var start = 0
        var hints = VoiceHints()
        var occurrences = [String:Int]()
        var carry:String?
        var previousSpeaker:String?
        var detachedTag:String?
        while start < lines.count {
            var end = Self.paragraphEnd(lines,start)
            var rows = lines[start..<end].map { $0.text.split(separator:" ") }
            while end < lines.count, let opening = lines[end].text.split(separator:" ").first,
                  Self.opens(opening), let row = rows.last, let tail = row.last, !Self.closes(tail),
                  rows.joined().reversed().first(where:{ Self.opens($0) || Self.closes($0) }).map({ Self.opens($0) && !Self.closes($0) }) == true {
                let limit = Self.paragraphEnd(lines,end)
                rows.append(contentsOf:lines[end..<limit].map { $0.text.split(separator:" ") })
                end = limit
            }
            let tokens = rows.flatMap { $0 }
            let positions = rows.enumerated().flatMap { i,row in
                row.indices.map { Position(line:start+i,offset:$0) }
            }
            let voices = [UInt8](repeating:0,count:tokens.count)
            var directions = [Delivery?](repeating:nil,count:tokens.count)
            var spans = [Span]()
            var opening:Int?
            for (i,token) in tokens.enumerated() {
                if opening == nil && Self.opens(token) { opening = i }
                guard let first = opening, Self.closes(token), first != i || token.count > 1 else { continue }
                opening = nil
                spans.append(Span(first:first,last:i,attributedAfter:false))
            }

            var proseStart = 0
            for span in spans {
                hints.observe(tokens[proseStart..<span.first])
                proseStart = span.last+1
            }
            hints.observe(tokens[proseStart..<(opening ?? tokens.count)])

            // Resolve direct tags before continuing an existing turn. A tag
            // introducing the next quote must not steal the preceding one.
            let previousTag = detachedTag
            detachedTag = nil
            for k in spans.indices {
                let first = spans[k].first, last = spans[k].last
                let prevEnd = k == 0 ? 0 : spans[k-1].last+1
                let nextStart = k+1 == spans.count ? tokens.count : spans[k+1].first
                let bridge = tokens[prevEnd..<first]
                let before = bridge.suffix(12)
                let after = tokens[(last+1)..<nextStart].prefix(22)
                let incoming = Self.speaker(before,preceding:true) ?? (k > 0 && spans[k-1].attributedAfter ? nil : Self.introduction(bridge.suffix(42)))
                let nextTag = nextStart < tokens.count && !after.isEmpty &&
                    (after.last!.hasSuffix(",") || after.last!.hasSuffix(":")) &&
                    !tokens[last].dropLast().hasSuffix(",")
                let following = nextTag ? nil : Self.delayed(after,allowSecond:nextStart == tokens.count)
                // A leading tag is stronger than a later, independent sentence.
                var name = k > 0 && spans[k-1].attributedAfter ? following ?? incoming : incoming ?? following
                spans[k].attributedAfter = following != nil && following == name
                if name == nil && after.isEmpty && nextStart == tokens.count && end < lines.count {
                    // A detached tag may be its own paragraph. Never jump
                    // over another quotation or borrow a leading tag from it.
                    var look = [Substring]()
                    var j = end
                    while j < lines.count && (j == end || !lines[j].indent) && look.count < 24 {
                        look += lines[j].text.split(separator:" ")
                        j += 1
                    }
                    let tag = look.prefix(while:{ !Self.opens($0) })
                    if tag.count == look.count || tag.last.map(Self.ends) == true {
                        name = Self.delayed(tag.prefix(22),allowSecond:false)
                        spans[k].attributedAfter = name != nil
                        if tag.count < look.count { detachedTag = name }
                    }
                }
                if name == nil && k == 0 && first > 0 { name = previousTag }
                if name == nil && k == 0 && first == 0 {
                    name = carry
                    let tag = normalized(after.prefix(2).joined(separator:" "))
                    if tag.count == 2 && ["she","he","they"].contains(tag[0]) &&
                        ["continued","added"].contains(tag[1]) { name = previousSpeaker }
                }
                // A PDF may put a self-introduction and a different speaker's
                // question in one paragraph. Classify the first before linking.
                if name == nil {
                    let intro = tokens[first...last].prefix(4).map { Self.tagToken($0).lowercased() }
                    if intro.count == 4 && intro.starts(with:["i","am","the"]) {
                        name = Self.speakingRole(intro[3])
                    }
                }
                spans[k].name = name
                if k > 0 {
                    let prev = spans[k-1]
                    let words = normalized(bridge.joined(separator:" "))
                    let another = words.contains(where:{ ["replied","answered","interrupted","retorted","objected","responded"].contains($0) })
                    let attribution = prev.attributedAfter && bridge.count <= 36 &&
                        bridge.filter(Self.ends).count <= 2 &&
                        !bridge.dropFirst(2).indices.contains { index in
                            let word = Self.tagToken(bridge[index])
                            guard Self.valid(word), word != prev.name else { return false }
                            // “Wait,” Mira said, looking at Owen. “Stay here.”
                            // A preposition introduces the listener, not a new subject.
                            let prior = bridge[index-1]
                            return Self.ends(prior) || !["to","at","toward","towards","with","beside","from","for","of"].contains(Self.tagToken(prior).lowercased())
                        }
                    let adjacent = bridge.isEmpty && !tokens[prev.last].dropLast().hasSuffix("?")
                    let pronounTag = words.count >= 2 && words.count <= 5 &&
                        ["he","she","they"].contains(words[0]) &&
                        ["said","murmured","whispered","continued","added"].contains(words[1]) &&
                        tokens[prev.last].dropLast().hasSuffix(",")
                    let continued = words.contains("continued") || words.contains("added") || pronounTag
                    let replyTag = normalized(after.prefix(3).joined(separator:" "))
                    let reply = replyTag.contains(where:{ ["answered","replied","retorted","interrupted","responded"].contains($0) })
                    let canLink = !reply && !(prev.name == nil && incoming != nil && !bridge.isEmpty) && (attribution || adjacent || continued) &&
                        !(another && !prev.attributedAfter) &&
                        (name == nil || prev.name == nil || prev.name == name)
                    if canLink {
                        spans[k].link = true
                        if name == nil { spans[k].name = prev.name }
                    }
                }
                let prefix = before.reversed().prefix { !Self.ends($0) }.reversed().suffix(4)
                let suffix = after.prefix(4).joined(separator:" ").prefix { !".!?".contains($0) }
                let cue = Delivery.infer([prefix.joined(separator:" "),nextTag ? "" : String(suffix)].joined(separator:" "),following:"")
                spans[k].cue = cue == .neutral ? nil : cue
            }
            carry = nil
            if let tail = spans.last, tail.attributedAfter {
                let rest = tokens.dropFirst(tail.last+1)
                let words = normalized(rest.joined(separator:" "))
                if rest.last?.hasSuffix(",") == true || words.contains("continued") || words.contains("added") {
                    carry = tail.name
                }
            }
            // Backfill only linked, still-unassigned portions, never an
            // explicit earlier speaker.
            for k in spans.indices.reversed() where k > 0 && spans[k].link && spans[k-1].name == nil {
                spans[k-1].name = spans[k].name
            }
            previousSpeaker = spans.last?.name
            let firstInParagraph = quotes.count
            for span in spans {
                let first = span.first, i = span.last
                let name = span.name
                let sentence = tokens[i].dropLast().last.map { ".,?!…".contains($0) } ?? false
                guard name != nil || sentence || i > first else { continue }
                let text = tokens[first...i].joined(separator:" ")
                let digest = Data(SHA256.hash(data:Data(text.utf8))).base64EncodedString()
                occurrences[digest,default:0] += 1
                let id = "q2-\(digest)-\(occurrences[digest]!)"
                let direction = span.cue
                for j in first...i {
                    directions[j] = direction
                }
                quotes.append(Quotation(id:id,first:positions[first].line,last:positions[i].line,
                    startOffset:positions[first].offset,endOffset:positions[i].offset,text:text,name:name,role:0,
                    continuesTurn:span.link && quotes.count > firstInParagraph))
            }
            var cursor = 0
            for row in rows {
                roles.append(Array(voices[cursor..<(cursor+row.count)]))
                deliveries.append(Array(directions[cursor..<(cursor+row.count)]))
                cursor += row.count
            }
            start = end
        }
        resolveDirectReplies(lines)
        var pool = VoiceProfiles(used:casting.memory.reservedProfiles())
        assignEnsemble(casting,hints:hints,pool:&pool)
        var usage = [Int](repeating:0,count:9)
        for role in names.values { usage[Int(role)] += 1 }
        // Resolve a linked turn only once, also when playback starts in
        // its middle. The opening fragment keys the persistent decision.
        for i in quotes.indices where quotes[i].name == nil && !quotes[i].continuesTurn {
            let q = quotes[i]
            var limit = i+1
            while limit < quotes.count && quotes[limit].continuesTurn && quotes[limit].name == nil { limit += 1 }
            let turn = i..<limit
            guard let question = SpeakerQuestion(directed:i,quotes:quotes,lines:lines) ?? SpeakerQuestion(q,lines:lines) ?? SpeakerQuestion(turn:i,quotes:quotes,lines:lines) else {
                // Newly recognized speakers can invalidate an older two-party
                // inference window. Keep resolved turns for this same file if
                // the speaker still exists and no explicit tag supersedes it.
                let boundary = (i > 0 && SpeakerQuestion.separated(quotes[i-1],q,lines)) ||
                    (limit < quotes.count && SpeakerQuestion.separated(quotes[limit-1],quotes[limit],lines))
                if !boundary, let saved = casting.memory.answer(q.id,candidates:names.keys.map { $0 }) {
                    for member in turn { apply(saved,to:member) }
                }
                continue
            }
            if question.confirmedFollowUp, let speaker = question.alternatingSpeaker {
                for member in turn { apply(speaker,to:member) }
                continue
            }
            for candidate in question.candidates {
                let key = candidate.lowercased()
                if names[key] != nil { continue }
                let slots = hints.slots(key)
                if let saved = casting.memory.assignment(key), slots.contains(Int(saved.slot)) {
                    names[key] = saved.slot
                    profiles[key] = saved.profile
                    usage[Int(saved.slot)] += 1
                } else if let vacant = slots.first(where:{ usage[Int($0)] == 0 }) {
                    names[key] = UInt8(vacant)
                    profiles[key] = pool.take(Int(vacant))
                    usage[Int(vacant)] += 1
                } else {
                    var cost = usage
                    for j in max(0,i-6)..<min(quotes.count,i+7) where !quotes[j].inferred {
                        cost[quotes[j].role] += 20
                    }
                    let slot = slots.min { cost[$0]<cost[$1] }!
                    names[key] = UInt8(slot)
                    profiles[key] = pool.take(slot)
                    usage[slot] += 1
                }
            }
            if let cached = casting.memory.answer(q.id,candidates:question.candidates) {
                for member in turn { apply(cached,to:member) }
            } else {
                questions.append((turn,question))
            }
        }
        casting.memory.store(names,profiles)
        // Manual choices do not consume or replace the original automatic slot.
        // Restoring Automatic therefore also restores its original variation.
        for key in Array(names.keys) {
            if let choice = casting.memory.chosenVoice(key) {
                names[key] = choice
                profiles[key] = 0
            }
        }
        for i in quotes.indices {
            guard let name = quotes[i].name, let role = casting.memory.chosenVoice(name) else { continue }
            setRole(role,profile:0,to:i)
        }
    }

    // Titles that can themselves identify a speaker. A mere mention, an
    // unspecified stranger or a generic pronoun is insufficient evidence.
    private static func speakingRole(_ word:String) -> String? {
        switch word {
        case "entity","oracle","archivist","gatekeeper","innkeeper","archmage","headmaster":
            return word.capitalized
        default: return nil
        }
    }

    // A asks B about something B just described. Require an immediate,
    // untagged answer that echoes the question, or the questioner explicitly
    // taking the next turn. Do this before allocating slots, even on a seek.
    private mutating func resolveDirectReplies(_ lines:[Line]) {
        let ignored:Set<String> = ["that","this","what","where","when","which","your","their","they","have","does","there","could","should","would","with","from","about","were"]
        for i in quotes.indices where i >= 2 && quotes[i].name == nil && !quotes[i].continuesTurn {
            let a = quotes[i-2], b = quotes[i-1], reply = quotes[i]
            guard let other = a.name, let asker = b.name, other != asker,
                  b.text.dropLast().last == "?", b.first <= a.last+3,
                  !(a.last+1..<max(a.last+1,b.first)).contains(where:{ lines[$0].indent }),
                  reply.first > b.last, reply.first <= b.last+3,
                  !(b.last+1..<reply.first).contains(where:{ lines[$0].indent }), reply.startOffset == 0, lines[reply.first].indent,
                  reply.endOffset+1 == lines[reply.last].text.split(separator:" ").count,
                  reply.last+1 == lines.count || lines[reply.last+1].indent else { continue }
            let nearby = quotes[max(0,i-4)..<min(quotes.count,i+3)]
            guard !nearby.contains(where:{ q in
                guard let name = q.name, q.first <= reply.last+4, q.last >= a.first-4 else { return false }
                return name != asker && name != other
            }) else { continue }
            let terms = Set(normalized(b.text).filter { $0.count >= 4 && !ignored.contains($0) })
            let response = normalized(reply.text)
            let echo = !terms.isDisjoint(with:response.prefix(5)) && !reply.text.contains("?")
            let confirmed = i+1 < quotes.count && quotes[i+1].name == asker &&
                quotes[i+1].first == reply.last+1 && !reply.text.contains("?")
            guard echo || confirmed else { continue }
            // An addressed third party, a broadcast or an intervening action
            // can change the speaker even in an otherwise two-person scene.
            let after = lines[b.last].text.split(separator:" ").dropFirst(b.endOffset+1)
            let wrapped = lines[b.last+1..<reply.first].map(\.text)
            let tag = normalized(([after.joined(separator:" ")] + wrapped).joined(separator:" "))
            guard tag.count == 2, tag.contains(asker.lowercased()),
                  !Self.verbs.isDisjoint(with:tag) else { continue }
            var gap = [Substring]()
            for row in a.last...b.first {
                let tokens = lines[row].text.split(separator:" ")
                let lo = row == a.last ? a.endOffset+1 : 0
                let hi = row == b.first ? b.startOffset : tokens.count
                gap += tokens[lo..<hi]
            }
            let bridge = normalized(gap.joined(separator:" ")).filter { $0 != "the" }
            guard bridge.isEmpty || (bridge.count == 2 && bridge.contains(other.lowercased()) &&
                                      !Self.verbs.isDisjoint(with:bridge)) else { continue }
            guard !b.text.contains(",") else { continue }
            quotes[i].name = other
        }
    }

    private var questions = [(Range<Int>,SpeakerQuestion)]()
    private var questionIndex = 0
    private mutating func apply(_ answer:String,to i:Int) {
        guard answer != "Unknown", let role = names[answer.lowercased()] else { return }
        quotes[i].name = answer
        quotes[i].inferred = true
        setRole(role,profile:profiles[answer.lowercased()] ?? 0,to:i)
    }

    // Reuse a preset only after all eight have been occupied. For a new
    // speaker prefer a voice that does not already share scenes with them.
    private(set) var profiles = [String:Int]()
    private var profileRows = [Int:[UInt8]]()
    func profile(line:Int,offset:Int) -> Int {
        guard let row = profileRows[line], row.indices.contains(offset) else { return 0 }
        return Int(row[offset])
    }

    // Reserve even saved candidates that have not yet been encountered.
    // Counting current speakers alone can duplicate a saved variation.
    private struct VoiceProfiles {
        var used:[Set<Int>]
        mutating func take(_ slot:Int) -> Int {
            let profile = ((used[slot].isEmpty ? 0 : 1)...255).first { !used[slot].contains($0) } ?? 0
            used[slot].insert(profile)
            return profile
        }
    }

    private mutating func assignEnsemble(_ casting:Casting,hints:VoiceHints,pool:inout VoiceProfiles) {
        let keys = quotes.map { $0.name?.lowercased() }
        var neighbors = [String:[String:Int]]()
        for i in quotes.indices {
            guard let key = keys[i] else { continue }
            for j in max(0,i-8)..<i where quotes[i].first-quotes[j].last <= 75 {
                guard let other = keys[j], key != other else { continue }
                let weight = i-j==1 ? 100 : 9-(i-j)
                neighbors[key,default:[:]][other,default:0] += weight
                neighbors[other,default:[:]][key,default:0] += weight
            }
        }
        var allocated = [String:UInt8]()
        var use = [Int](repeating:0,count:9)
        for key in Set(keys.compactMap({$0})) {
            if let a = casting.memory.assignment(key), hints.slots(key).contains(Int(a.slot)) {
                allocated[key] = a.slot
                profiles[key] = a.profile
                use[Int(a.slot)] += 1
            }
        }
        for key in keys.compactMap({$0}) where allocated[key] == nil {
            var cost = use
            for (neighbor,weight) in neighbors[key] ?? [:] {
                if let slot = allocated[neighbor] { cost[Int(slot)] += weight*10 }
            }
            let slots = hints.slots(key)
            let choice = slots.first { use[$0] == 0 } ?? slots.min { cost[$0]<cost[$1] }!
            profiles[key] = pool.take(choice)
            use[choice] += 1
            allocated[key] = UInt8(choice)
        }
        names = allocated
        for i in quotes.indices {
            guard let key = keys[i], let role = names[key] else { continue }
            setRole(role,profile:profiles[key] ?? 0,to:i)
        }
    }

    private mutating func setRole(_ role:UInt8,profile:Int,to i:Int) {
        let q = quotes[i]
        quotes[i].role = Int(role)
        for line in q.first...q.last {
            let lo = line == q.first ? q.startOffset : 0
            let hi = line == q.last ? q.endOffset + 1 : roles[line].count
            if profile > 0 && profileRows[line] == nil {
                profileRows[line] = Array(repeating:0,count:roles[line].count)
            }
            for offset in lo..<hi {
                roles[line][offset] = role
                if profileRows[line] != nil { profileRows[line]![offset] = profile == 0 ? 0 : UInt8(1+(profile-1)%255) }
            }
        }
    }

    // Resolve before synthesis so a late result cannot change voice
    // halfway through a sentence. Never wait for the rest of the book.
    mutating func resolve(from start:Position,through end:Position,memory:SpeakerMemory) async {
        while questionIndex < questions.count {
            let (turn,question) = questions[questionIndex]
            let q = quotes[turn.lowerBound], tail = quotes[turn.upperBound-1]
            if q.first > end.line || (q.first == end.line && q.startOffset >= end.offset) { break }
            questionIndex += 1
            if tail.last < start.line || (tail.last == start.line && tail.endOffset < start.offset) { continue }
            if Task.isCancelled { return }
            let suggestion = try? await Advisor.suggest(context:question.excerpt,quote:q.text,names:question.candidates)
            if Task.isCancelled { return }
            let answer:String
            if let suggestion, suggestion != "Unavailable", suggestion != "Unknown" { answer = suggestion }
            else if question.structural, let candidate = question.alternatingSpeaker { answer = candidate }
            else if suggestion == "Unknown" { answer = "Unknown" }
            else { continue }
            let choice = question.alternatingSpeaker.map { $0 == answer ? answer : "Unknown" } ?? answer
            memory[q.id] = choice
            for member in turn { apply(choice,to:member) }
        }
    }

    // A complete sentence immediately introducing speech can contain
    // a parenthetical or a coordinated action before the speaking verb.
    private static func introduction(_ bridge:ArraySlice<Substring>) -> String? {
        guard let last = bridge.last, ends(last) || last.hasSuffix(":") || last.hasSuffix(",") else { return nil }
        var clause = Array(bridge.dropLast().reversed().prefix { !ends($0) }.reversed()) + [last]
        if let first = clause.first, first.hasSuffix(","), ["luckily","fortunately","meanwhile","finally","instead","thankfully","however","then","suddenly","eventually"].contains(tagToken(first).lowercased()) {
            clause.removeFirst()
        }
        let words = clause.map(tagToken)
        let lower = words.map { $0.lowercased() }
        guard words.count >= 2, valid(words[0]), !titles.contains(lower[0]) else { return nil }
        var i = 1
        if clause[0].hasSuffix(","), ["who","having"].contains(lower[1]),
           let close = clause.indices.dropFirst().first(where:{clause[$0].hasSuffix(",")}) {
            i = close+1
        }
        if i < words.count && modifiers.contains(lower[i]) { i += 1 }
        if i < words.count && lower[i...].starts(with:["spoke","up"]) {
            let tail = lower.dropFirst(i+2)
            guard tail.isEmpty || tail.starts(with:["with"]) && tail.contains(where:{["suggestion","question","idea","warning","reply","answer"].contains($0)}) else { return nil }
            return words[0]
        }
        if i < words.count && lower[i...].starts(with:["chimed","in"]) && i+2 == words.count { return words[0] }
        if i < words.count && verbs.contains(lower[i]) && i+1 == words.count { return words[0] }
        if words.count >= 4, lower[words.count-2] == "and", verbs.contains(lower.last!),
           !words.dropFirst().contains(where:valid),
           Set(lower.dropFirst()).isDisjoint(with:["he","she","they","someone","that","who","when","if"]) { return words[0] }
        return nil
    }

    private static let modifiers:Set<String> = ["also","then","finally","suddenly","again","quietly","simply","quickly","immediately","softly","slowly","calmly","hesitantly","eventually"]

    private static func delayed(_ tail:ArraySlice<Substring>,allowSecond:Bool) -> String? {
        var clause = [Substring](), sentences = 0
        for (idx,word) in tail.enumerated() {
            clause.append(word)
            guard ends(word) || idx == tail.count-1 else { continue }
            if let direct = speaker(clause[...],preceding:false) { return direct }
            let w = clause.map(tagToken)
            let lower = w.map { $0.lowercased() }
            if lower.starts(with:["it","was"]) && w.count >= 4 &&
                (lower.contains("spoke") || !verbs.isDisjoint(with:lower)) {
                if valid(w[2]) { return w[2] }
            }
            if let i = lower.firstIndex(of:"voice"), let j = lower.lastIndex(of:"to"),
               i < j, lower.contains("belonged"), j+1 < w.count, valid(w[j+1]) { return w[j+1] }
            if let first = w.first, valid(first), lower.contains("and"), let v = lower.lastIndex(where:verbs.contains),
               v > 1 && lower[v-1] == "and" && !w.dropFirst().contains(where:valid) { return first }
            sentences += 1
            // A pronoun tag already accounts for the speech. The next
            // sentence may describe another character's reaction.
            if !allowSecond || sentences == 2 || !verbs.isDisjoint(with:lower) { break }
            clause = []
        }
        return nil
    }

    private static func valid(_ raw:String) -> Bool {
        raw.first?.isUppercase == true && !skip.contains(raw.lowercased()) &&
            raw.allSatisfy { $0.isLetter || $0 == "-" || $0 == "’" }
    }

    private static let verbs:Set<String> = [
        "said","says","asked","asks","answered","replied","replies","called",
        "cried","murmured","whispered","whispers","shouted","yelled","screamed",
        "questioned","agreed","teased","probed","inquired","remarked","clarified","suggested","confirmed","declared","corrected","protested","responded","retorted","interrupted","objected","warned","promised","admitted","began","ordered","pleaded","added","continued","insisted","muttered","exclaimed","laughed","sighed","explained"
    ]
    private static let skip:Set<String> = [
        "a","an","the","then","instead","however","suddenly","finally","i","we","they","it","you","and","but","she","he","someone",
        "somebody","everyone","nobody","another","who","what","where","when","how","why","after","as","while"
    ]
    private static func speaker(_ context:ArraySlice<Substring>,preceding:Bool) -> String? {
        var words = [String]()
        for raw in (preceding ? Array(context.reversed()) : Array(context)) {
            if preceding && ends(raw) { break }
            words.append(tagToken(raw))
            if !preceding && ends(raw) { break }
        }
        if preceding { words.reverse() }
        let lower = words.map { $0.lowercased() }
        let subject = lower.first == "even" ? 1 : 0
        if !preceding, words.indices.contains(subject), valid(words[subject]) {
            let first = words[subject]
            let index = lower.count > subject+1 && modifiers.contains(lower[subject+1]) ? subject+2 : subject+1
            if lower.dropFirst(index).starts(with:["chimed","in"]) || lower.dropFirst(index).starts(with:["spoke","up"]) { return first }
        }
        guard let verb = lower.lastIndex(where:verbs.contains) else { return nil }
        let indirect = lower.dropFirst(verb+1).contains { ["that","if","whether","what"].contains($0) }
        if preceding && indirect { return nil }
        if verb == 2 && lower[verb-2] == "the", let role = speakingRole(lower[verb-1]) {
            return indirect ? nil : role
        }
        if !preceding && verb == 0 && lower.count >= 3 && lower[1] == "the",
           let role = speakingRole(lower[2]) { return indirect ? nil : role }
        // A name after "said to" is the listener. Don't attach a more distant name.
        var j = verb == 0 ? 1 : verb-1
        if verb == 0 && j+1 < words.count && titles.contains(lower[j]) { j += 1 }
        if verb >= 2 && j > 0 && !context.contains(where:{ $0.hasSuffix(",") && $0.dropLast() == words[j-1] }) && valid(words[j]) && valid(words[j-1]) &&
            !titles.contains(lower[j-1]) { j -= 1 }
        if verb > 0 && j > 0 && !valid(words[j]) && (lower[j].hasSuffix("ly") || modifiers.contains(lower[j])) { j -= 1 }
        guard words.indices.contains(j), let head = words[j].first, head.isUppercase,
              !skip.contains(lower[j]), words[j].allSatisfy({ $0.isLetter || $0 == "-" || $0 == "’" })
        else { return nil }
        if verb == 0 && !preceding && j <= 2 { return words[j] }
        if !preceding && (verb > 2 || j > 0) {
            guard j == 1 && (titles.contains(lower[0]) || ["then","suddenly","finally"].contains(lower[0])) else { return nil }
        }
        return words[j]
    }
}
