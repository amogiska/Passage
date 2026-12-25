import AVFoundation
import Foundation
import Speech

// Analyze only synthetic local fixtures. No asset-installation, microphone,
// SFSpeechRecognizer, external transcription or file-discovery fallback.
private struct Word {
    let text: String
    let time: Double?
}

private func words(_ s: String) -> [String] {
    s.lowercased().split { !$0.isNumber && !$0.isLetter }.map(String.init)
}

// Align on words, so an ASR insertion or substitution does not shift all
// subsequent line starts. Only exact matches receive a measured start time.
private func align(_ expected: [String], _ heard: [Word]) -> (errors: Int, starts: [Int: Double]) {
    var costs = Array(repeating: Array(0...heard.count), count: expected.count + 1)
    for i in expected.indices {
        costs[i + 1][0] = i + 1
        for j in heard.indices {
            let sub = expected[i] == heard[j].text ? 0 : 1
            costs[i + 1][j + 1] = min(costs[i][j] + sub, costs[i][j + 1] + 1, costs[i + 1][j] + 1)
        }
    }
    var i = expected.count, j = heard.count
    let errors = costs[i][j]
    var starts = [Int: Double]()
    while i > 0 && j > 0 {
        let same = expected[i-1] == heard[j-1].text
        if costs[i][j] == costs[i-1][j-1] + (same ? 0 : 1) {
            i -= 1
            j -= 1
            if same { starts[i] = heard[j].time }
        } else if costs[i][j] == costs[i-1][j] + 1 {
            i -= 1
        } else {
            j -= 1
        }
    }
    return (errors, starts)
}

private func read(_ path: String) throws -> String {
    try String(contentsOfFile: path, encoding: .utf8)
}

@available(macOS 26, *)
private func transcribe(_ path: String, _ locale: Locale) async throws -> [Word] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let model = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                  attributeOptions: [.audioTimeRange])
    let analyzer = SpeechAnalyzer(modules: [model])
    async let collected: [Word] = {
        var output = [Word]()
        for try await result in model.results {
            for run in result.text.runs {
                let text = String(result.text[run.range].characters)
                output += words(text).map { Word(text: $0, time: run.audioTimeRange?.start.seconds) }
            }
        }
        return output
    }()
    _ = try await analyzer.analyzeSequence(from: file)
    try await analyzer.finalizeAndFinishThroughEndOfInput()
    let output = try await collected
    guard !output.isEmpty else { throw CheckError.empty(path) }
    return output
}

private enum CheckError: Error {
    case empty(String)
    case invalidCues
    case noMatches
}

@available(macOS 26, *)
private func checkLines(_ engine: String, _ locale: Locale) async throws {
    let prefix = "build/" + engine
    let lines = try read("build/long.txt").split(whereSeparator: \.isNewline).map { words(String($0)) }
    let cues = try JSONDecoder().decode([Double].self, from: Data(contentsOf: URL(fileURLWithPath: prefix + "-cues.json")))
    guard lines.count == 6, lines.allSatisfy({ !$0.isEmpty }), cues.count == lines.count,
          cues == cues.sorted(), cues.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw CheckError.invalidCues }
    let result = align(lines.flatMap { $0 }, try await transcribe(prefix + "-long.wav", locale))
    var offset = 0, errors = [Double]()
    for (i, line) in lines.enumerated() {
        defer { offset += line.count }
        guard let observed = result.starts[offset] else {
            print(engine, "line", i + 1, "first word not aligned")
            continue
        }
        let delta = cues[i] - observed
        errors.append(abs(delta))
        print(engine, "line", i + 1, String(format: "cue %.3f ASR %.3f delta %+.3f s", cues[i], observed, delta))
    }
    guard let peak = errors.max() else { throw CheckError.noMatches }
    print(engine, "aligned", errors.count, "of", cues.count,
          String(format: "mean absolute %.3f s, max %.3f s", errors.reduce(0, +) / Double(errors.count), peak))
}

@main struct Transcribe {
    static func main() async {
        guard #available(macOS 26, *),
              let locale = await SpeechTranscriber.installedLocales.first(where: { $0.identifier == "en_US" }) else {
            print("SKIP local English SpeechTranscriber unavailable. Nothing was installed.")
            return
        }
        do {
            let engines = CommandLine.arguments.contains("--all") ? ["kokoro", "qwen", "fish", "breeze"] : ["kokoro"]
            let expected = words(try read("Fixtures/Return.txt"))
            for engine in engines {
                var heard = [Word]()
                for idx in 1...6 {
                    heard += try await transcribe("build/\(engine)-first-\(idx).wav", locale)
                }
                let result = align(expected, heard)
                print(engine, "word edits", result.errors, "reference words", expected.count)
                if result.errors > 0 { print("ASR:", heard.map(\.text).joined(separator: " ")) }
                if CommandLine.arguments.contains("--long") { try await checkLines(engine, locale) }
            }
        } catch {
            print("Local transcription check failed", error)
            exit(1)
        }
    }
}
