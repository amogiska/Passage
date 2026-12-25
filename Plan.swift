import Foundation

enum Delivery:String, CaseIterable {
    case neutral, curious, soft, urgent, somber, bright
    static let tags:[String:Delivery] = [
        "[curious]":.curious, "[crying]":.somber, "[whispers]":.soft,
        "[shouts]":.urgent, "[cheerful]":.bright, "[neutral]":.neutral
    ]
    static func infer(_ text:String, following:String) -> Delivery {
        // Look past closing dialogue for a speech attribution.
        let next = normalized(following).prefix(6)
        var words = Set(normalized(text))
        if text.contains("”") || text.contains("\"") || text.contains("’") {
            words.formUnion(next)
        }
        if !words.isDisjoint(with:["whispered","whispers","murmured","softly","hushed"]) { return .soft }
        if !words.isDisjoint(with:["sobs","cried","sobbed","wept","crying","grief","mourned"]) { return .somber }
        if !words.isDisjoint(with:["shouted","shouts","screamed","yelled","hurry","urgent"]) { return .urgent }
        if !words.isDisjoint(with:["laughed","giggled","delighted","cheered"]) { return .bright }
        if text.contains("?") { return .curious }
        if text.contains("!") { return .urgent }
        return .neutral
    }
}

struct Position {
    let line:Int
    var offset:Int = 0
}
struct Segment {
    let request:Utterance
    let delivery:Delivery
    let marks:[(line:Int,word:Int)]
    let count:Int
    let next:Position
    let role:Int

    // A pause after a quote and before "she said" should be shorter
    // than a full sentence pause. Preserve all pauses inside the phrase.
    static func performance(_ text:String,role:Int,delivery:Delivery,paragraph:Bool,transition:Bool) -> Utterance {
        var u = Utterance(text:text,role:role,tone:delivery.rawValue)
        if transition { u.tailMS = 110 }
        else if paragraph { u.tailMS = 420 }
        else if delivery == .somber || delivery == .soft { u.tailMS = 345 }
        else if delivery == .urgent { u.tailMS = 145 }
        else { u.tailMS = 235 }
        return u
    }

    // Permit multi-word labels (including abbreviations in parentheses)
    // that cross a visual wrap. Avoid cutting before a unit or spaced slash.
    private static func startsField(_ lines:[Line],at p:Position) -> Bool {
        var remaining = 4
        for i in p.line..<lines.count {
            if i != p.line && lines[i].indent { return false }
            for word in lines[i].text.split(separator:" ").dropFirst(i == p.line ? p.offset : 0) {
                if word.hasSuffix(":") { return true }
                guard word.first?.isUppercase == true, word.allSatisfy({ $0.isLetter }) else { return false }
                remaining -= 1
                if remaining == 0 { return false }
            }
        }
        return false
    }

    // A visual wrap is never a speech boundary. Keep the source line
    // for each word so that a single clip may span a page turn.
    static func make(_ lines:[Line],from start:Position,cast:Cast? = nil) -> Segment? {
        var parts = [String](), marks = [(Int,Int)](), count = 0, length = 0
        var role = 0, profile = 0
        var direction:Delivery?
        var explicit:Delivery?
        var fields = 0
        var next = start
        outer: for i in start.line..<lines.count {
            let tokens = lines[i].text.split(separator:" ")
            let offset = i == start.line ? start.offset : 0
            for j in offset..<tokens.count {
                let token = String(tokens[j])
                if count == 0, let tag = Delivery.tags[token.lowercased()] {
                    explicit = tag
                    continue
                }
                let spoken = !normalized(token).isEmpty
                if let cast, spoken {
                    let current = cast.role(line:i,offset:j)
                    let tone = cast.delivery(line:i,offset:j)
                    let variant = cast.profile(line:i,offset:j)
                    if count > 0 && (current != role || tone != direction || variant != profile) { break outer }
                    profile = variant
                    direction = tone
                    role = current
                }
                if spoken && marks.last?.0 != i { marks.append((i,count)) }
                if spoken { count += 1 }
                parts.append(token)
                length += token.count+1
                let last = j+1 == tokens.count
                next = last ? Position(line:i+1) : Position(line:i,offset:j+1)
                let clean = token.trimmingCharacters(in:CharacterSet(charactersIn:"”’\"')]"))
                let ends = clean.last.map { ".!?…".contains($0) } == true &&
                    !["mr.","mrs.","ms.","dr.","prof.","e.g.","i.e."].contains(clean.lowercased())
                let paragraph = last && (i+1 == lines.count || lines[i+1].indent)
                // PDFs flatten status tables into one paragraph. A numeric
                // value (including a fraction) can take many spoken words.
                // Break at complete fields, never at a visual line boundary.
                if token.hasSuffix(":") { fields += 1 }
                let fieldBoundary = fields >= 2 && count >= 6 &&
                    (token.hasSuffix("]") || (token.last?.isNumber == true &&
                     token.allSatisfy { $0.isNumber || "/.,+-".contains($0) })) &&
                    !paragraph && startsField(lines,at:next)
                if count > 0 && (ends || paragraph || fieldBoundary || length >= 380 ||
                    (length > 260 && clean.last.map { ",;:—".contains($0) } == true)) { break outer }
            }
        }
        guard count > 0 else { return nil }
        let text = parts.joined(separator:" ")
        let newParagraph = next.line >= lines.count || (next.offset == 0 && lines[next.line].indent)
        let newRole = cast?.role(line:next.line,offset:next.offset) ?? 0
        let transition = !newParagraph && newRole != role
        let delivery = explicit ?? direction ?? Delivery.infer(text,following:"")
        var request = performance(text,role:role,delivery:delivery,
                                  paragraph:newParagraph,transition:transition)
        if profile > 0 { request.profile = profile }
        return Segment(request:request,delivery:delivery,marks:marks,count:count,next:next,role:role)
    }
    func cues(_ rendered:Rendered,duration:Double) -> [(Int,Double)] {
        marks.map { line,word in
            let fraction = Double(word)/Double(count)
            let starts = rendered.starts
            if word == 0 { return (line,0) }
            if starts.count < marks.count { return (line,duration*fraction) }
            let index = min(starts.count-1,Int((fraction*Double(starts.count)).rounded()))
            return (line,starts[index])
        }
    }
}
