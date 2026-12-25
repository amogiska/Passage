import AppKit

let face = NSFont(name:"Georgia",size:19) ?? NSFont.systemFont(ofSize:19)
let column: CGFloat = 500
let leading: CGFloat = 29

func normalized(_ text:String) -> [String] {
    text.lowercased().filter { $0 != "’" && $0 != "'" }
        .split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

struct Line {
    let text:String
    let indent:Bool
}

struct Book {
    var lines = [Line]()
    var words = [String]()
    var lineOf = [Int]()
    var positions = [String:[Int]]()
    var starts = [Int]()
    init(_ source:String) {
        var widths = [String:CGFloat]()
        func width(_ s:String) -> CGFloat {
            if let w = widths[s] { return w }
            let w = (s as NSString).size(withAttributes:[.font:face]).width
            widths[s] = w
            return w
        }
        let space = width(" ")
        for paragraph in source.split(whereSeparator: \.isNewline) {
            var line = "", indent = true, used:CGFloat = 26
            func finish() {
                guard !line.isEmpty else { return }
                starts.append(words.count)
                for word in normalized(line) {
                    positions[word,default:[]].append(words.count)
                    lineOf.append(lines.count)
                    words.append(word)
                }
                lines.append(Line(text:line,indent:indent))
                line = ""
                used = 0
                indent = false
            }
            for token in paragraph.split(whereSeparator: \.isWhitespace) {
                let word = String(token)
                let w = width(word)
                if used + w + space > column - 4 { finish() }
                if !line.isEmpty { line += " "; used += space }
                line += word
                used += w
                if line.count > 200 { finish() }
            }
            finish()
        }
    }

    func chapterStart(_ n:Int) -> Int? {
        let prefix = "chapter \(n) "
        return lines.firstIndex { ($0.text.lowercased()+" ").hasPrefix(prefix) }
    }

    // Vote for possible offsets from recent words, then score bounded
    // alignments with gaps. A distant seek needs stronger evidence.
    func match(_ transcript:String, near cursor:Int) -> Int? {
        let heard = Array(normalized(transcript).suffix(12))
        guard heard.count >= 2 else { return nil }
        var votes = [Int:Int]()
        for (i,w) in heard.enumerated() {
            guard let hits = positions[w], hits.count <= 1800 else { continue }
            for hit in hits { votes[hit-i,default:0] += 1 }
        }
        var ends = Set<Int>()
        for (offset,count) in votes where count >= 2 {
            let end = offset + heard.count - 1
            for k in -2...2 where words.indices.contains(end+k) { ends.insert(end+k) }
        }
        for k in max(0,cursor-2)..<min(words.count,cursor+25) { ends.insert(k) }
        var best:Int?, high = 0, runner = 0
        for end in ends.sorted() where words[end] == heard.last {
            let local = abs(end-cursor) <= 24
            if local && end < cursor { continue }
            var score = 3, hits = 1, j = end-1, i = heard.count-2
            while j >= 0 && i >= 0 {
                if words[j] == heard[i] { score += 3; hits += 1 }
                else if j > 0 && words[j-1] == heard[i] { j -= 1; score += 1; hits += 1 }
                else if i > 0 && words[j] == heard[i-1] { i -= 1; score += 1; hits += 1 }
                else { score -= 2 }
                i -= 1
                j -= 1
            }
            guard hits >= (local ? 2 : 4), score >= (local ? 4 : 10) else { continue }
            if local { score += 4 }
            if score > high { runner = high; high = score; best = end }
            else { runner = max(runner,score) }
        }
        return high > runner ? best : nil
    }
}

struct Spread {
    let rows:Int, columns:Int
    init(_ size:CGSize) {
        rows = max(1,Int((size.height-54)/leading))
        columns = size.width >= 1140 ? 2 : 1
    }
    var capacity:Int { rows*columns }
    func first(_ line:Int) -> Int { line / capacity * capacity }
}
