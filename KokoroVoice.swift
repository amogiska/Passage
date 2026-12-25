import Foundation
import FluidAudio

@main struct Voice {
    static func main() async {
        AppLogger.minimumLevel = .error
        AppLogger.mirrorsToConsole = false
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let directory = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let engine = KokoroAneManager(defaultVoice:KokoroCast.ids[0],directory:directory)
        do {
            try await engine.initialize()
            while let line = readLine() {
                let u = try JSONDecoder().decode(Utterance.self,from:Data(line.utf8))
                guard KokoroCast.ids.indices.contains(u.role) else { exit(2) }
                // Kokoro has no prompt channel. Preserve the voice and shape
                // the delivery with sentence rhythm, pitch and relative level.
                let (pace,pitch,level,pause) = performance(u)
                let gap = Duration.milliseconds(pause)
                await engine.setPunctuationPauses([".":gap,"!":gap,"?":gap,"…":gap])
                let factor = pow(2.0,pitch/12)
                let text = u.text.trimmingCharacters(in:CharacterSet(charactersIn:"“”\""))
                let r = try await engine.synthesizeDetailed(text:text,voice:KokoroCast.ids[u.role],speed:Float(pace/factor))
                let rate = (Double(r.sampleRate)*factor).rounded()
                // The cached English vocabulary assigns 16 to space. Ignore
                // punctuation-only groups and BOS/EOS when counting words.
                var frame = 0, boundary = true, starts = [Double]()
                for (id,n) in zip(r.inputIds,r.predictedDurations) {
                    if id == 16 || id == 0 { boundary = true }
                    else if boundary && id > 16 {
                        starts.append(Double(frame))
                        boundary = false
                    }
                    frame += Int(n)
                }
                let scale = Double(r.samples.count) / rate / Double(max(frame,1))
                var data = try JSONEncoder().encode(master(r.samples,rate:rate,starts:starts.map { $0 * scale },voice:KokoroCast.names[u.role],request:u,level:level))
                data.append(10)
                FileHandle.standardOutput.write(data)
            }
        } catch {
            fputs("Offline Kokoro synthesis failed.\n", stderr)
            exit(1)
        }
    }
}

private func performance(_ request:Utterance) -> (Double,Double,Float,Int) {
    let style:(Double,Double,Float,Int)
    switch request.tone {
    case "urgent": style = (1.08,0.65,1.12,75)
    case "curious": style = (1.00,0.45,1.02,105)
    case "somber": style = (0.91,-0.55,0.91,160)
    case "soft": style = (0.94,-0.35,0.81,130)
    case "bright": style = (1.05,0.70,1.06,85)
    default: style = (request.role == 0 ? 0.99 : 1.01,0,1,105)
    }
    let variant = (request.profile ?? 0) % 7
    let semitones = [0.0,-0.85,0.8,-1.2,1.15,-0.45,0.45][variant]
    return (style.0,style.1+semitones,style.2,style.3)
}

func master(_ samples:[Float], rate:Double, starts:[Double], voice:String,
            request:Utterance, level:Float) throws -> Rendered {
    func encode(_ pcm:[Float], _ marks:[Double]) throws -> Rendered {
        let data = try AudioWAV.data(from:pcm,sampleRate:rate,normalize:false)
        return Rendered(wav:data,starts:marks,voice:voice,attempt:0)
    }
    if request.tailMS < 0 || samples.isEmpty { return try encode(samples,starts) }
    let window = max(1,Int(rate/100))
    var first = samples.count, last = 0, active = 0
    var energy = 0.0, peak:Float = 0
    for lo in stride(from:0,to:samples.count,by:window) {
        let hi = min(lo+window,samples.count)
        var sum = 0.0
        for sample in samples[lo..<hi] {
            peak = max(peak,abs(sample))
            sum += Double(sample*sample)
        }
        let power = sum / Double(hi-lo)
        if power > 0.002*0.002 {
            first = min(lo,first)
            last = hi
        }
        if power > 0.008*0.008 {
            energy += sum
            active += hi-lo
        }
    }
    guard first < last, active > 0 else { return try encode(samples,starts) }
    let lo = max(0,first-Int(rate*0.055))
    let hi = min(samples.count,last+Int(rate*0.085))
    let rms = sqrt(energy/Double(active))
    let gain = min(0.94/peak,Float(min(2.0,0.076/rms)) * level)
    var pcm = samples[lo..<hi].map { $0 * gain }
    let fade = min(pcm.count/2,Int(rate*0.005))
    for k in 0..<fade {
        let weight = Float(k)/Float(fade)
        pcm[k] *= weight
        pcm[pcm.count-1-k] *= weight
    }
    let gap = Int(rate*Double(request.tailMS)/1000)
    pcm += [Float](repeating:0,count:max(0,gap-(hi-last)))
    let marks = starts.map { max(0,$0-Double(lo)/rate) }
    return try encode(pcm,marks)
}
