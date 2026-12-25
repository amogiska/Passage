import Foundation

struct SpeakerQuestion {
    let candidates:[String]
    let excerpt:String
    var alternatingSpeaker:String?
    var structural = false
    var confirmedFollowUp = false

    // A paragraph heading or ornamental divider ends the conversation.
    static func separated(_ left:Quotation,_ right:Quotation,_ lines:[Line]) -> Bool {
        guard left.last+1 < right.first else { return false }
        for row in lines[(left.last+1)..<right.first] where row.indent {
            let text = row.text
            let compact = text.filter { !$0.isWhitespace }
            if compact.count >= 3 && compact.allSatisfy({ "*#~•·—–-_=⁂".contains($0) }) { return true }
            if ["⁂","❦","◆"].contains(compact) { return true }
            let words = normalized(text)
            if let first = words.first, ["chapter","part","book","scene","prologue","epilogue","interlude"].contains(first),
               words.count <= 8 { return true }
        }
        return false
    }

    // Group split quotes by paragraph. Count complete turns between named
    // anchors on both sides, requiring exactly two local participants.
    init?(turn i:Int, quotes:[Quotation], lines:[Line]) {
        func start(_ k:Int) -> Int {
            var p = quotes[k].first
            while p > 0 && !lines[p].indent && p > quotes[k].first-8 { p -= 1 }
            return p
        }
        let q = quotes[i], p = start(i)
        var end = q.last
        while end+1 < lines.count && !lines[end+1].indent && end < q.last+5 { end += 1 }
        let paragraph = lines[p...end].map(\.text).joined(separator:" ")
        let narrative = paragraph.replacingOccurrences(of:#"“[^”]*”|"[^"]*""#,with:" ",options:.regularExpression)
        let words = normalized(narrative)
        guard !words.contains(where:Self.uncertain.contains), !words.contains("both"),
              paragraph.contains(q.text), i > 0, i+1 < quotes.count else { return nil }
        var parties = [String](), anchors = [(Int,String)]()
        for delta in [-1,1] {
            var count = 0, j = i, last = p
            while quotes.indices.contains(j+delta) && abs(j-i) < 9 {
                let prev = j
                j += delta
                let pos = start(j)
                let gap = start(max(j,prev))-quotes[min(j,prev)].last
                guard gap <= 8 && abs(pos-p) < 48,
                      !Self.separated(quotes[min(j,prev)],quotes[max(j,prev)],lines) else { break }
                if pos != last { count += 1; last = pos }
                if let name = quotes[j].name, !quotes[j].inferred {
                    if !parties.contains(name) { parties.append(name) }
                    if !anchors.contains(where:{ $0.0.signum() == delta }) {
                        guard count > 0 && count <= 5 else { return nil }
                        anchors.append((delta*count,name))
                    }
                }
                if count >= 6 { break }
            }
        }
        guard parties.count == 2, anchors.count == 2 else { return nil }
        func predicted(_ anchor:(Int,String)) -> String {
            anchor.0.isMultiple(of:2) ? anchor.1 : parties.first(where:{$0 != anchor.1})!
        }
        let who = predicted(anchors[0])
        guard who == predicted(anchors[1]) else { return nil }
        let mention = parties.filter { words.contains($0.lowercased()) }
        if !words.isEmpty && !mention.isEmpty && !mention.contains(who) { return nil }
        candidates = parties
        alternatingSpeaker = who
        structural = words.isEmpty
        // A asks, B answers, an untagged follow-up question, B explicitly
        // replies. Require the two-party scan above AND four uninterrupted
        // paragraphs, with no action, addressee or other speaker in the tags.
        if i >= 2, paragraph == q.text, q.text.dropLast().last == "?", !q.text.contains(","),
           quotes[i-2].name == who, quotes[i-2].text.dropLast().last == "?",
           let respondent = quotes[i-1].name, respondent != who, quotes[i+1].name == respondent,
           quotes[i-1].text.dropLast().last != "?", quotes[i+1].text.dropLast().last != "?" {
            func simpleTag(_ k:Int,_ name:String,_ verbs:Set<String>) -> Bool {
                let turn = quotes[k]
                guard lines[turn.first].indent, turn.startOffset == 0 else { return false }
                var last = turn.last
                while last+1 < lines.count && !lines[last+1].indent && last < turn.last+3 { last += 1 }
                if k < i && last+1 != quotes[k+1].first { return false }
                let suffix = lines[turn.last].text.split(separator:" ").dropFirst(turn.endOffset+1)
                let tag = normalized(([suffix.joined(separator:" ")] + lines[(turn.last+1)..<(last+1)].map(\.text)).joined(separator:" "))
                return tag.count == 2 && tag.contains(name.lowercased()) && !verbs.isDisjoint(with:tag)
            }
            confirmedFollowUp = end+1 == quotes[i+1].first &&
                simpleTag(i-2,who,["asked","inquired","questioned"]) &&
                simpleTag(i-1,respondent,["said","answered","replied"]) &&
                simpleTag(i+1,respondent,["answered","replied"])
        }
        excerpt = "Two-person conversation. Last attributed turn by \(anchors[0].1) is \(-anchors[0].0) turns before the target. Next attributed turn by \(anchors[1].1) is \(anchors[1].0) turns after it. Normal turn-taking suggests \(who). Check the target in context.\n" +
            lines[max(0,p-2)...min(lines.count-1,end+2)].map { ($0.indent ? "\n" : " ") + $0.text }.joined()
    }

    // A directed question identifies the listener. Require the surrounding
    // two-person exchange to corroborate the other participant.
    init?(directed i:Int, quotes:[Quotation], lines:[Line]) {
        guard i > 0, i+1 < quotes.count, let a = quotes[i-1].name, let b = quotes[i+1].name,
              a != b, !Self.separated(quotes[i-1],quotes[i],lines),
              !Self.separated(quotes[i],quotes[i+1],lines), !quotes[i-1].inferred, !quotes[i+1].inferred,
              quotes[i].first-quotes[i-1].last < 40, quotes[i+1].first-quotes[i].last <= 3 else { return nil }
        let q = quotes[i]
        var pos = q.first
        while pos > 0 && !lines[pos].indent && pos > q.first-3 { pos -= 1 }
        let before = (lines[pos..<q.first].map(\.text) + [lines[q.first].text.split(separator:" ").prefix(q.startOffset).joined(separator:" ")]).joined(separator:" ")
        let w = normalized(before)
        guard w.contains("to"), w.contains(b.lowercased()), w.contains("turned"),
              w.last.map({ ["asked","probed","said","whispered","called"].contains($0) }) == true,
              !w.contains(where:Self.uncertain.contains) else { return nil }
        guard let turn = w.lastIndex(of:"turned"), turn+2 < w.count, w[turn+1] == "to",
              w[turn+2] == b.lowercased(), turn > 0,
              ["he","she","they",a.lowercased()].contains(w[turn-1]) else { return nil }
        candidates = [a]  // The addressee cannot also be the asker.
        alternatingSpeaker = a
        structural = true
        excerpt = "Previous speaker: \(a). Next speaker: \(b). " + before + " " + q.text
    }

    // Require evidence outside quoted words in this paragraph. A name in
    // a vocative or an earlier paragraph alone is insufficient.
    init?(_ quote:Quotation, lines:[Line]) {
        var start = quote.first, end = quote.last
        while start > 0 && !lines[start].indent && start > quote.first-5 { start -= 1 }
        while end+1 < lines.count && !lines[end+1].indent && end < quote.last+4 { end += 1 }
        guard end-start < 16 else { return nil }
        let paragraph = lines[start...end].map(\.text).joined(separator:" ")
        guard paragraph.contains(quote.text), paragraph.count < 1500 else { return nil }
        let narration = paragraph.replacingOccurrences(of:#"“[^”]*”|"[^"]*""#,with:" ",options:.regularExpression)
        let tokens = narration.replacingOccurrences(of:"'",with:"’").split(whereSeparator:{ !$0.isLetter && $0 != "-" && $0 != "’" }).map(String.init)
        let words = tokens.map { $0.lowercased() }
        guard !words.contains(where:Self.uncertain.contains), !words.contains("both") else { return nil }
        var list = [String]()
        for i in tokens.indices where tokens[i].first?.isUppercase == true &&
            !Self.ignore.contains(words[i]) && tokens[i].count < 40 {
            if !list.contains(tokens[i]) { list.append(tokens[i]) }
        }
        guard !list.isEmpty, list.count <= 6 else { return nil }
        if let first = list.first, tokens.first == first, words.count >= 4,
           ["noticed","saw","watched","heard","faced"].contains(words[1]),
           words.contains("turned"), words.contains("and"), paragraph.hasSuffix(quote.text) {
            candidates = [first]
            alternatingSpeaker = first
            structural = true
            excerpt = paragraph
            return
        }
        if list.count > 1 {
            for i in words.indices where words[i] == "and" && i > 0 && i+1 < words.count {
                if list.contains(tokens[i-1]) && list.contains(tokens[i+1]) { return nil }
            }
            guard words.contains(where:Self.speech.contains) else { return nil }
        }
        // Require an action or speech cue. Avoid a lone name in a heading,
        // an object of a preposition or a name merely mentioned in passing.
        guard tokens.indices.contains(where:{ i in
            guard list.contains(tokens[i]), i+1 < tokens.count else { return false }
            let verb = words[i+1]
            return verb.hasSuffix("ed") || Self.actions.contains(verb) || Self.speech.contains(verb)
        }) else { return nil }
        candidates = list
        excerpt = paragraph
        if list.count == 1, tokens.first == list.first, words.count >= 2,
           ["nodded","mimicked","noticed","frowned","grinned","smiled","shrugged"].contains(words[1]) {
            alternatingSpeaker = list[0]
            structural = true
        }
    }
    private static let ignore:Set<String> = ["a","an","the","in","at","on","with","when","where","as","while","then","but","instead","and","or","after","before","suddenly","finally","i","he","she","we","they","it","this","that","his","her","their","there","now","no","only","for","from","to","you","my","our","what","who","why","how","outside","inside","behind","without","meanwhile","perhaps","later","some"]
    private static let uncertain:Set<String> = ["someone","somebody","nobody","unknown","unseen","either","crowd","stranger","anonymous","voice","silent","silently","silence","radio","broadcast","recording","recorder","phone","telephone","television","loudspeaker","screen","speaker","intercom","message","sign","poster","letter","note","wrote","painted"]
    private static let actions:Set<String> = ["took","held","shut","stood","sat","rose","ran","gave","put","saw","got","went","let","set","did","brought","came","turned","looked","bent","wore","shook","drew","read","smiled","grinned","laughed","nodded","shrugged"]
    private static let speech:Set<String> = ["said","replied","asked","answered","cried","whispered","shouted","told","called","spoke","continued","added","murmured","says","asks","replies"]
}
