import AVFoundation
import Speech

// Per document and engine, in memory only. The old worker can still be
// unwinding after Stop, so accesses from two render queues are serialized.
final class RecentSpeech {
    private let lock = NSLock()
    private var entries = [(Utterance,Rendered)]()
    func lookup(_ request:Utterance) -> Rendered? {
        lock.withLock { entries.last(where:{ $0.0 == request })?.1 }
    }
    func remember(_ request:Utterance,_ clip:Rendered) {
        lock.withLock {
            entries.removeAll { $0.0 == request }
            entries.append((request,clip))
            while entries.count > 8 || entries.reduce(0,{ $0 + $1.1.wav.count }) > 16<<20 {
                entries.removeFirst()
            }
        }
    }
}

final class Narrator: NSObject, AVAudioPlayerDelegate {
    private let worker = Process(), input = Pipe(), output = Pipe()
    private let queue = DispatchQueue(label:"local.passage.voice",qos:.userInitiated)
    private var preparation:Task<Void,Never>?
    private var player:AVAudioPlayer?
    private var speed:Float = 1
    var currentRate:Float? { player?.rate }
    func setSpeed(_ step:Int) {
        speed = Float(min(20,max(10,step))) / 10
        player?.rate = speed
        if player != nil { fill() }
    }
    #if PASSAGE_TESTS
    var onPrepared:((Int,Double,Bool)->Void)?
    #endif
    var onClip:((Rendered)->Void)?
    var onCue:((Int,Double,Double)->Void)?
    private struct Clip {
        let segment:Segment
        let rendered:Rendered
        let start:Position
        let audio:AVAudioPlayer
        let cached:Bool
    }
    private var pending = [Clip]()
    private var inFlight = 0
    private var audibleEnd = Position(line:0)
    private var audibleClip:Clip?
    private var failure:Position?
    var onProgress:((Int)->Void)?
    private var lead:Double { pending.reduce(0) { $0 + $1.audio.duration } / Double(speed) }
    private var limitReached:Bool {
        // Qwen can build a larger reserve during easy prose before a burst
        // of short dialogue. Bound retained audio even at double speed.
        let qwen = backend.id == "qwen"
        return pending.count >= (qwen ? 48 : 16) || lead >= (qwen ? 90 : 30) ||
            pending.reduce(0) { $0 + $1.rendered.wav.count } >= 16<<20
    }
    private var playingStart = Position(line:0)
    private(set) var resumeOffset = 0
    var onBuffering:((Position)->Void)?
    private var preparing = false
    private var position = Position(line:0)
    private let recent:RecentSpeech
    private let casting:Casting
    private let backend:any SpeechBackend
    // Only one preparation task at a time, gated by preparing on main.
    private lazy var cast:Cast = Cast(lines,casting:casting)
    private var voiceLabel = ""
    private var moreComing = true
    private var timer:Timer?
    private var cues = [(Int,Double)]()
    private var cueIndex = 0
    private var stopped = false
    private let lines:[Line]
    private let update:(Int,Delivery,String)->Void, finish:(String)->Void
    init(_ lines:[Line],casting:Casting = Casting(),backend:any SpeechBackend = VoiceRuntime.backend,recent:RecentSpeech = RecentSpeech(),update:@escaping(Int,Delivery,String)->Void,finish:@escaping(String)->Void) {
        self.recent = recent
        self.backend = backend
        self.casting = casting
        self.lines = lines
        self.update = update
        self.finish = finish
    }
    func start(_ index:Int,offset:Int = 0) throws {
        try VoiceRuntime.configure(worker,backend:backend)
        worker.standardInput = input
        worker.standardOutput = output
        worker.standardError = CommandLine.arguments.contains("--test") ? FileHandle.standardError : FileHandle.nullDevice
        try worker.run()
        position = Position(line:index,offset:offset)
        fill()
    }
    func stop() {
        stopped = true
        preparation?.cancel()
        timer?.invalidate()
        player?.stop()
        // Preserve the audible turn even if deep prefetch evicted it.
        if let clip = audibleClip { recent.remember(clip.segment.request,clip.rendered) }
        audibleClip = nil
        pending.removeAll()
        if worker.isRunning { worker.terminate() }
    }
    private func fill() {
        // One planner, one serial speech worker. While a request is being
        // synthesized, resolve and direct its successor in parallel.
        guard !stopped, !preparing, moreComing, inFlight < (backend.id == "qwen" ? 3 : 2), !limitReached else { return }
        preparing = true
        let index = position
        preparation = Task.detached(priority:.userInitiated) { [weak self] in
            guard let self else { return }
            if let preview = Segment.make(self.lines,from:index,cast:self.cast) {
                // Segment.transition consults the next token. Resolve it
                // before selecting the tail pause, even on the first play.
                let boundary = Position(line:preview.next.line,offset:preview.next.offset+1)
                await self.cast.resolve(from:index,through:boundary,memory:self.casting.memory)
                if Task.isCancelled { return }
            }
            var result = Segment.make(self.lines,from:index,cast:self.cast)
            if let segment = result {
                result = await Director.direct(segment,lines:self.lines,from:index,backend:self.backend.id)
            }
            if !Task.isCancelled { await self.enqueue(result,from:index) }
        }
    }
    @MainActor private func enqueue(_ result:Segment?,from start:Position) {
        guard !stopped, failure == nil else { return }
        preparing = false
        guard let segment = result else {
            moreComing = false
            startWhenReady()
            return
        }
        position = segment.next
        inFlight += 1
        render(segment,from:start)
        fill()
    }
    // Keep blocking pipe reads off Swift's cooperative task pool.
    private func render(_ segment:Segment,from start:Position) {
        queue.async { [weak self] in
            guard let self else { return }
            do {
                let cached = self.recent.lookup(segment.request)
                let rendered = try cached ?? self.synthesize(segment.request)
                try VoiceRuntime.validate(rendered,role:segment.role,backend:self.backend)
                DispatchQueue.main.async {
                    guard !self.stopped, self.failure == nil else { return }
                    self.inFlight -= 1
                    guard let audio = try? AVAudioPlayer(data:rendered.wav),
                          let last = rendered.starts.last, last < audio.duration else {
                        self.failRender(at:start)
                        return
                    }
                    audio.enableRate = true
                    self.recent.remember(segment.request,rendered)
                    self.pending.append(Clip(segment:segment,rendered:rendered,start:start,
                                             audio:audio,cached:cached != nil))
                    #if PASSAGE_TESTS
                    self.onPrepared?(self.pending.count,self.lead,self.player?.isPlaying == true)
                    #endif
                    self.fill()
                    self.startWhenReady()
                }
            } catch {
                DispatchQueue.main.async {
                    self.failRender(at:start)
                }
            }
        }
    }
    // A later synthesis failure must not silence valid speech already queued.
    private func failRender(at start:Position) {
        guard !stopped, failure == nil else { return }
        failure = start
        moreComing = false
        inFlight = 0
        preparation?.cancel()
        startWhenReady()
    }
    private func endPlayback() {
        if let failure {
            onBuffering?(failure)
            finish("\(backend.title) failed. Check Settings → Speech.")
        } else { finish("End of text") }
    }
    private(set) var cacheHits = 0
    private func synthesize(_ request:Utterance) throws -> Rendered {
        var packet = try JSONEncoder().encode(request)
        packet.append(10)
        try self.input.fileHandleForWriting.write(contentsOf:packet)
        var bytes = Data()
        while bytes.last != 10 && bytes.count < 16<<20 {
            let part = self.output.fileHandleForReading.availableData
            if part.isEmpty { throw ImportError.invalid }
            bytes.append(part)
        }
        return try JSONDecoder().decode(Rendered.self,from:bytes)
    }
    // A short spoken tag cannot cover the cost of designing a new voice.
    // Measure runway in playback seconds, including at higher playback rates.
    private func startWhenReady() {
        guard player == nil, !stopped else { return }
        let complete = !moreComing && inFlight == 0
        guard let first = pending.first else {
            if complete { endPlayback() }
            return
        }
        let target:Double
        switch backend.id {
        case "kokoro": target = 0
        case "qwen": target = 4
        default: target = first.audio.duration >= 5 ? 6.5 : 7.5
        }
        // Don't hold a recovered sentence waiting for a second long one.
        let recovering = audibleClip != nil
        // A cached first clip can be shorter than a cold worker startup.
        // Count it toward the same reserve as freshly rendered audio.
        guard complete || lead >= (recovering ? 2 : target) ||
              pending.count >= (recovering ? 2 : 5) || limitReached else {
            onProgress?(Int(lead.rounded()))
            return
        }
        play()
    }
    private func play() {
        guard !pending.isEmpty else { return }
        let clip = pending.removeFirst()
        let segment = clip.segment, rendered = clip.rendered, audio = clip.audio
        if clip.cached { cacheHits += 1 }
        audibleClip = clip
        playingStart = clip.start
        audibleEnd = segment.next
        let character = segment.role == 0 ? "Narrator" : "Role " + String(segment.role)
        voiceLabel = character + " · " + rendered.voice
        onClip?(rendered)
        player = audio
        audio.delegate = self
        // Set before play. Line cues stay in media time across live rate changes.
        audio.rate = speed
        audio.volume = CommandLine.arguments.contains("--test") || CommandLine.arguments.contains("--check-voice") || CommandLine.arguments.contains("--mute-preview") ? 0 : 1
        cues = segment.cues(rendered,duration:audio.duration)
        if CommandLine.arguments.contains("--test") {
            print("Clip",segment.count,"words,",rendered.starts.count,"onsets,",audio.duration,"seconds, cues",cues)
        }
        cueIndex = 0
        guard audio.play() else { finish("Audio output unavailable"); return }
        let delivery = segment.delivery
        advance(delivery)
        let clock = Timer(timeInterval:0.025,repeats:true) { [weak self] _ in self?.advance(delivery) }
        timer = clock
        RunLoop.main.add(clock,forMode:.common)
        fill()
    }
    private func advance(_ delivery:Delivery) {
        guard !stopped, let player else { return }
        while cueIndex < cues.count && player.currentTime >= cues[cueIndex].1 {
            // Only the audible clip can advance the resume point. Prefetch
            // may already be several sentences ahead on this same line.
            resumeOffset = cues[cueIndex].0 == playingStart.line ? playingStart.offset : 0
            update(cues[cueIndex].0,delivery,voiceLabel)
            onCue?(cues[cueIndex].0,cues[cueIndex].1,player.currentTime)
            cueIndex += 1
        }
    }
    func audioPlayerDidFinishPlaying(_ audio: AVAudioPlayer, successfully flag: Bool) {
        guard !stopped, player === audio else { return }
        timer?.invalidate()
        player = nil
        guard flag else { finish("Playback interrupted"); return }
        if !pending.isEmpty { play() }
        else if !moreComing && inFlight == 0 { endPlayback() }
        else if audibleEnd.line < lines.count { onBuffering?(audibleEnd) }
    }
}

final class Listener {
    private let engine = AVAudioEngine()
    private var task:SFSpeechRecognitionTask?
    private var timer:Timer?
    private var installed = false, stopped = false
    private var generation = 0
    let hear:(String)->Void, fail:(String)->Void
    init(hear:@escaping(String)->Void, fail:@escaping(String)->Void) {
        self.hear = hear
        self.fail = fail
    }
    func start() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self, !self.stopped else { return }
                guard status == .authorized else { self.fail("Speech permission unavailable"); return }
                AVCaptureDevice.requestAccess(for:.audio) { [weak self] ok in
                    DispatchQueue.main.async {
                        guard let self, !self.stopped else { return }
                        if ok { self.begin() } else { self.fail("Microphone permission unavailable") }
                    }
                }
            }
        }
    }
    private func reset() {
        generation += 1
        timer?.invalidate()
        if installed { engine.stop(); engine.inputNode.removeTap(onBus:0); installed = false }
        task?.cancel()
        task = nil
    }
    func stop() { stopped = true; reset() }
    private func begin() {
        reset()
        guard !stopped else { return }
        guard let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"en-US")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            fail("On-device US English recognition unavailable"); return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let node = engine.inputNode, format = node.outputFormat(forBus:0)
        guard format.sampleRate > 0, format.channelCount > 0 else { fail("No microphone input"); return }
        node.installTap(onBus:0,bufferSize:2048,format:format) { buffer,_ in request.append(buffer) }
        installed = true
        do { try engine.start() } catch { fail("Could not start microphone"); return }
        let id = generation
        task = recognizer.recognitionTask(with:request) { [weak self] result,error in
            DispatchQueue.main.async {
                guard let self, self.generation == id else { return }
                if let result { self.hear(result.bestTranscription.formattedString) }
                if error != nil { self.fail("Recognition stopped. Check local speech availability and retry.") }
                else if result?.isFinal == true { self.begin() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval:50,repeats:false) { [weak self] _ in self?.begin() }
    }
}
