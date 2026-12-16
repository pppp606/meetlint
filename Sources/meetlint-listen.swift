// Captures the audio playing on this Mac (for example, the other participants in a meeting app) and the microphone,
// and transcribes both in real time with Apple's on-device speech recognition.
// The two are recognized separately: lines are labeled "others" (what plays on the Mac) and "me" (the microphone).
// Audio is not saved by default. Only finalized utterances are appended to a file, with timestamps.
// Usage: meetlint-listen [--out <file>] [--locale <id>] [--seconds <n>] [--no-mic] [--no-echo-cancellation]
//                       [--volatile] [--volatile-log] [--save-audio <file.caf>] [--voices]
//        meetlint-listen --install-model [--locale <id>]
//        meetlint-listen --install-voice-model
//        meetlint-listen --release-models
// --locale: language to transcribe, as a locale identifier (default: ja-JP if the Mac's language is Japanese, en-US otherwise).
// --no-mic: transcribe only what plays on the Mac.
// --no-echo-cancellation: read the microphone without voice processing. With speakers, the microphone then also
//   picks up the other participants.
// --volatile: print in-progress results. --volatile-log: also record them in the output file ("final": false).
// --input <file>: transcribe an audio file (as "others") instead of capturing; ends when it is read. For trying things out.
// --save-audio: also save the captured audio (as converted for recognition). The microphone goes to <file>-mic.caf.
// --voices (experimental): tell the other participants apart by voice. Each "others" line then says which voice it was,
//   "voice 2", numbered in the order they are heard; lines under a second get none, and so does each voice's first
//   line (a voice is numbered when it is heard again, so that one odd-sounding line does not add a participant). Runs on this Mac;
//   voices named in Meetlint are remembered in voices.json in MEETLINT_DIR (default ~/.local/share/meetlint) and
//   recognized in later meetings ("Voice 2 is 田中 (known voice)"; MEETLINT_KNOWN_VOICE_THRESHOLD, default 0.55; what is
//   heard of them is added there when as alike as MEETLINT_VOICE_ADAPT_THRESHOLD, default 0.75, or when named);
//   the first run downloads the voice model (about 20 MB, from Hugging Face). MEETLINT_VOICE_THRESHOLD (default 0.5)
//   sets how alike two lines must sound to be the same voice: higher splits more. A voice learns only from a line of
//   2 s or more that is clearly theirs (0.1 beyond the threshold), so that it cannot drift towards someone else.
// --install-voice-model: only get the voice model of --voices ready (downloading it if it is not on this Mac), and end.
//   Prints nothing when it is ready already. Meetlint runs this when the setting is turned on, and at launch while it is on.
// --install-model: only get the speech model for the language ready (downloading it if it is not on this Mac), and end.
//   Prints nothing when it is ready already. Meetlint runs this at launch, so that the first meeting starts at once.
// --release-models: give back every speech model this tool has reserved, and end. macOS removes a model nobody
//   reserves when it needs the space; the next start reserves its language again (and downloads it if it is gone).
// MEETLINT_FAKE_MODEL_DOWNLOAD=1 (or =fail): before the real check, print the lines of a model download that takes
//   about ten seconds (or fails halfway), to see how the panel shows it. Nothing is downloaded.
// Stop with Ctrl+C. The first run asks for the "System Audio Recording" and "Microphone" permissions.
import AVFoundation
import AVFAudio
import CoreAudio
import CoreMedia
import FluidAudio
import Foundation
import Speech

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("Error: " + message + "\n").utf8))
    exit(1)
}

func check(_ status: OSStatus, _ what: String) {
    if status != noErr { fail("failed to \(what) (OSStatus \(status))") }
}

/// The audio tap and the aggregate device used to read from it.
final class SystemAudioTap {
    private(set) var tapID = AudioObjectID(kAudioObjectUnknown)
    private(set) var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private(set) var format: AVAudioFormat!

    func start(handler: @escaping (AVAudioPCMBuffer) -> Void) {
        // Capture the whole system output mixed down to mono. Playback is left untouched.
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "meetlint-listen"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        check(AudioHardwareCreateProcessTap(description, &tapID), "create the audio tap")

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var streamDescription = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &streamDescription), "read the tap format")
        guard let format = AVAudioFormat(streamDescription: &streamDescription) else { fail("cannot interpret the tap format") }
        self.format = format

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "meetlint-listen-tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "create the aggregate device")

        let queue = DispatchQueue(label: "meetlint-listen.tap")
        check(AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { _, input, _, _, _ in
            guard let source = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
                  source.frameLength > 0,
                  let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: source.frameLength)
            else { return }
            copy.frameLength = source.frameLength
            let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: source.audioBufferList))
            let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
            for (a, b) in zip(from, to) {
                if let src = a.mData, let dst = b.mData { memcpy(dst, src, Int(min(a.mDataByteSize, b.mDataByteSize))) }
            }
            handler(copy)
        }, "register the audio reader")
        check(AudioDeviceStart(deviceID, procID), "start capturing audio")
    }

    func stop() {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        if deviceID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(deviceID) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
    }
}

/// The microphone, read through AVAudioEngine. With echo cancellation, the input goes through Apple's voice processing,
/// which removes what the Mac itself is playing from the microphone signal.
final class MicrophoneCapture {
    private let engine = AVAudioEngine()

    func start(echoCancellation: Bool, handler: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        if echoCancellation {
            try input.setVoiceProcessingEnabled(true)
            // Voice processing lowers the volume of other audio by default. Keep that to the minimum.
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1)
        else { throw NSError(domain: "meetlint-listen", code: 1, userInfo: [NSLocalizedDescriptionKey: "no input device"]) }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate * 0.1), format: format) { buffer, _ in
            // Voice processing can deliver several channels. The first one carries the voice.
            guard let source = buffer.floatChannelData?[0], buffer.frameLength > 0,
                  let copy = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
                  let destination = copy.floatChannelData?[0]
            else { return }
            copy.frameLength = buffer.frameLength
            memcpy(destination, source, Int(buffer.frameLength) * MemoryLayout<Float>.size)
            handler(copy)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Where results go: the JSONL file and the screen. Two recognizers write here, so writes are serialized.
final class Output: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    let started = Date()

    init(handle: FileHandle) { self.handle = handle }

    func write(record: [String: Any], line: String?) {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) {
            handle.write(data + Data("\n".utf8))
        }
        if let line { print(line) }
    }

    func close() { try? handle.close() }
}

/// --voices: tells the voices in one source apart. The source's audio is kept for the last two minutes; when an
/// utterance is finalized, its span is turned into a voice embedding (WeSpeaker, through FluidAudio, on this Mac) and
/// compared with the mean of each voice heard so far. Close enough to one, it is that voice; otherwise, if it is long
/// enough to trust, a new voice. A number, once given, never changes. Lines under a second get none: too little to tell.
///
/// Voices the user named are remembered (remember(directory:)): voices.json in Meetlint's folder keeps each one's name
/// and mean embedding, and a later meeting starts with them. One heard again, closer than knownThreshold (stricter, as
/// a wrong name is worse than none), gets its number at once and "Voice 2 is 田中 (known voice)" is printed. The names
/// come from Meetlint, which writes voice-names.json ({"2": "田中"}) when the user names a voice.
final class Voices: @unchecked Sendable {
    private let manager: OfflineDiarizerManager
    private let threshold: Float
    /// How far beyond its threshold a line must be for a voice to learn from it.
    private let learnMargin: Float = 0.1
    private let knownThreshold: Float
    private let lock = NSLock()
    private let rate = 16_000
    /// --input reads a whole file before the first line is recognized: then everything is kept.
    var keepSeconds = 120
    private var samples: [Float] = []   // 16 kHz mono, the last keepSeconds
    private var dropped = 0             // samples before samples[0], since the start
    private var converter: AVAudioConverter?
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private struct Voice {
        var mean: [Float]            // the running mean of its normalized embeddings
        var count: Int
        var number: Int?             // the number shown: once heard twice, or at once for a remembered one
        var person: String?          // its id in voices.json: named by the user, or remembered from a meeting before
        var name: String?
        var known = false            // remembered, and not heard in this meeting yet
        var renamed = false          // named in this meeting: its name goes to voices.json
        var heard: [Float] = []      // the mean of what was heard of it in this meeting only
        var heardCount = 0
        var stored: [Float]?         // remembered: its embedding in voices.json, and that one's weight
        var storedCount = 0
    }
    /// How alike what was heard of a remembered voice must be to what is remembered, for it to be added there when the
    /// user did not name it: recognized wrongly, someone else's voice would otherwise be mixed into theirs.
    private let adaptThreshold: Float = ProcessInfo.processInfo.environment["MEETLINT_VOICE_ADAPT_THRESHOLD"].flatMap(Float.init) ?? 0.75
    private var voices: [Voice] = []
    private var given = 0
    private var peopleFile: String?
    private var namesFile: String?
    private var namesModified: Date?
    private var loaded: Set<String> = []   // the ids read from voices.json at the start
    /// A remembered voice's weight in its mean, at most: so that it keeps adapting to how it sounds now.
    private let rememberedWeight = 20
    /// Called when a voice gets a name (recognized as someone remembered: `known`; or named by the user) or loses it.
    var onName: ((_ number: Int, _ name: String?, _ known: Bool) -> Void)?
    /// A line the user said is someone else's in Meetlint: `line` is its "12.3-15.6", `number` nil for nobody's.
    var onFix: ((_ line: String, _ number: Int?, _ name: String?) -> Void)?
    private var fixesFile: String?
    private var fixesModified: Date?
    private var fixed: [String: Int] = [:]

    /// The name voice `number` has now, if any.
    func name(of number: Int) -> String? {
        voices.first { $0.number == number }?.name
    }

    private init(manager: OfflineDiarizerManager, threshold: Float, knownThreshold: Float) {
        self.manager = manager
        self.threshold = threshold
        self.knownThreshold = knownThreshold
    }

    /// Starts with the voices remembered in `directory`/voices.json, and takes names from voice-names.json there.
    func remember(directory: String) {
        peopleFile = directory + "/voices.json"
        namesFile = directory + "/voice-names.json"
        fixesFile = directory + "/voice-fixes.json"
        try? FileManager.default.removeItem(atPath: directory + "/voice-names.json")   // a meeting before's
        try? FileManager.default.removeItem(atPath: directory + "/voice-fixes.json")
        for person in Self.people(at: directory + "/voices.json") {
            guard let id = person["id"] as? String, let name = person["name"] as? String,
                  let mean = (person["embedding"] as? [NSNumber])?.map({ $0.floatValue }), !mean.isEmpty else { continue }
            loaded.insert(id)
            let weight = min(person["count"] as? Int ?? 1, rememberedWeight)
            voices.append(Voice(mean: mean, count: weight, number: nil, person: id, name: name, known: true,
                                stored: mean, storedCount: weight))
        }
        if !loaded.isEmpty { print("Voices: \(loaded.count) remembered") }
    }

    private static func people(at path: String) -> [[String: Any]] {
        guard let data = FileManager.default.contents(atPath: path),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return json["people"] as? [[String: Any]] ?? []
    }

    /// Loads the model, downloading it the first time. A download prints "Downloading the voice model …", then
    /// "Downloading the voice model: 40%" every 10%, then "Installed the voice model": Meetlint shows it as a notice.
    static func prepare() async throws -> Voices {
        let manager = OfflineDiarizerManager(config: OfflineDiarizerConfig())
        // Loaded here rather than with manager.prepareModels(), which has no way to tell how a download is going.
        final class Progress: @unchecked Sendable {
            let lock = NSLock()
            var started = false
            var printed = -1
        }
        let progress = Progress()
        let models = try await OfflineDiarizerModels.load(progressHandler: { update in
            // With the model on this Mac already, a download of no files is reported too: not a download.
            guard case .downloading(_, let files) = update.phase, files > 0 else { return }
            // The download is the first half of fractionCompleted; compiling the models is the second.
            let percent = min(100, Int(update.fractionCompleted * 200))
            progress.lock.withLock {
                if !progress.started {
                    progress.started = true
                    print("Downloading the voice model (first run only, about 20 MB, from Hugging Face) …")
                }
                if percent / 10 > progress.printed / 10 {
                    progress.printed = percent
                    print("Downloading the voice model: \(percent)%")
                }
            }
        })
        manager.initialize(models: models)
        if progress.lock.withLock({ progress.started }) { print("Installed the voice model") }
        let environment = ProcessInfo.processInfo.environment
        let threshold = environment["MEETLINT_VOICE_THRESHOLD"].flatMap(Float.init) ?? 0.5
        let knownThreshold = environment["MEETLINT_KNOWN_VOICE_THRESHOLD"].flatMap(Float.init) ?? 0.55
        return Voices(manager: manager, threshold: threshold, knownThreshold: knownThreshold)
    }

    /// From the source's audio thread, with the same buffers the recognizer gets.
    func feed(_ buffer: AVAudioPCMBuffer) {
        if converter == nil { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter else { return }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, converted.frameLength > 0, let data = converted.floatChannelData?[0] else { return }
        lock.lock()
        samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(converted.frameLength)))
        let excess = samples.count - keepSeconds * rate
        if excess > rate * 10 {   // trim in steps, not on every buffer
            samples.removeFirst(excess)
            dropped += excess
        }
        lock.unlock()
    }

    /// A stretch of an utterance and whose voice it was (nil: could not tell).
    struct Piece { let start: Double; let end: Double; let voice: Int? }

    /// Who spoke when in the utterance heard from `start` to `end` seconds after the start: pieces in order.
    /// The recognizer's utterances often run over several speakers (an answer, a "yes", the next question), so an
    /// utterance of a few seconds or more is first split by speaker (pyannote segmentation, within the utterance),
    /// and each of its speakers is matched with the voices heard so far.
    func pieces(start: Double, end: Double) async -> [Piece] {
        applyNames()
        applyFixes()
        let seconds = end - start
        let whole = [Piece(start: start, end: end, voice: nil)]
        guard seconds >= 1 else { return whole }
        let span: [Float]? = lock.withLock {
            let from = Int(start * Double(rate)) - dropped, to = Int(end * Double(rate)) - dropped
            return from >= 0 && to <= samples.count && from < to ? Array(samples[from..<to]) : nil
        }
        guard let span else { return whole }
        // The stretches to tell apart: for an utterance of a few seconds or more, the speech segments pyannote finds in
        // it (they break where a speaker stops, so where another takes over); otherwise the whole utterance.
        var stretches: [(start: Double, end: Double)] = [(0, seconds)]
        if seconds >= 4, let result = try? await manager.process(audio: span), !result.segments.isEmpty {
            stretches = result.segments.map { (Double($0.startTimeSeconds), Double($0.endTimeSeconds)) }.sorted { $0.start < $1.start }
        }
        // One embedding per stretch long enough to tell (always embedSpans, so that all are alike and comparable).
        let long = stretches.indices.filter { stretches[$0].end - stretches[$0].start >= 1 }
        guard !long.isEmpty,
              let embeddings = try? await manager.embedSpans(
                audioSource: ArrayAudioSampleSource(samples: span), spans: long.map { stretches[$0].start..<stretches[$0].end }),
              embeddings.count == long.count
        else { return whole }
        // The longest first, so that a short interjection cannot start a voice before the main speaker is matched.
        var voiceOf: [Int: Int] = [:]
        for k in long.indices.sorted(by: { stretches[long[$0]].end - stretches[long[$0]].start > stretches[long[$1]].end - stretches[long[$1]].start }) {
            let i = long[k]
            voiceOf[i] = match(normalized(embeddings[k]), seconds: stretches[i].end - stretches[i].start)
        }
        // Pieces in order; a stretch too short to tell goes with the one before it (or after, at the start).
        var pieces: [Piece] = []
        for (i, stretch) in stretches.enumerated() {
            let voice = voiceOf[i] ?? (long.contains(i) ? nil : pieces.last?.voice ?? long.first { $0 > i }.flatMap { voiceOf[$0] })
            let a = start + stretch.start, b = start + stretch.end
            if let last = pieces.last, last.voice == voice {
                pieces[pieces.count - 1] = Piece(start: last.start, end: b, voice: voice)
            } else {
                pieces.append(Piece(start: a, end: b, voice: voice))
            }
        }
        return pieces
    }

    private func normalized(_ v: [Float]) -> [Float] {
        let length = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return length > 0 ? v.map { $0 / length } : []
    }

    private func cosine(_ a: [Float], _ b: [Float]) -> Float {
        let dot = zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
        let na = sqrt(a.reduce(0) { $0 + $1 * $1 }), nb = sqrt(b.reduce(0) { $0 + $1 * $1 })
        return dot / max(na * nb, 1e-6)
    }

    /// The voice an embedding belongs to: the closest one heard so far if close enough, else a new one if the speaker
    /// spoke long enough to trust (`seconds`), else nil.
    ///
    /// A new voice gets its number only when it is heard a second time; until then its line has none. One line that
    /// sounds unlike anyone (too short, a laugh, a cough, a different tone) would otherwise add a number that is never
    /// heard again, or a second number for someone who sounds different at first.
    ///
    /// A remembered voice not heard yet in this meeting is matched only from a line long enough to trust, and only when
    /// closer than knownThreshold; the one beyond its threshold by the most wins.
    private func match(_ embedding: [Float], seconds: Double) -> Int? {
        guard !embedding.isEmpty else { return nil }
        var best = -1
        var bestMargin: Float = -2
        var bestSimilarity: Float = -2
        for i in voices.indices where !voices[i].known || seconds >= 2 {
            let similarity = cosine(voices[i].mean, embedding)
            let margin = similarity - (voices[i].known ? knownThreshold : threshold)
            if margin > bestMargin { best = i; bestMargin = margin; bestSimilarity = similarity }
        }
        if ProcessInfo.processInfo.environment["MEETLINT_VOICE_DEBUG"] != nil {
            FileHandle.standardError.write(Data(String(
                format: "voices: %.1f s, closest %@ at %.2f (threshold %.2f)\n", seconds,
                best < 0 ? "none" : voices[best].name ?? "voice \(voices[best].number.map(String.init) ?? "new")", bestSimilarity,
                best < 0 ? threshold : voices[best].known ? knownThreshold : threshold
            ).utf8))
        }
        guard best >= 0, bestMargin >= 0 else {
            // A new voice only from a line long enough to trust; a short one that matches nobody stays without.
            if seconds >= 2 { voices.append(Voice(mean: embedding, count: 1, number: nil, heard: embedding, heardCount: 1)) }
            return nil
        }
        // Learned from only when clearly theirs, and long enough to trust: a line of someone else that only just
        // passes would otherwise move the voice towards them, and then take more and more of their lines.
        if seconds >= 2, bestMargin >= learnMargin {
            let n = Float(voices[best].count)
            voices[best].mean = zip(voices[best].mean, embedding).map { ($0 * n + $1) / (n + 1) }
            voices[best].count += 1
            let h = Float(voices[best].heardCount)
            voices[best].heard = h == 0 ? embedding : zip(voices[best].heard, embedding).map { ($0 * h + $1) / (h + 1) }
            voices[best].heardCount += 1
        }
        if voices[best].number == nil {
            given += 1
            voices[best].number = given
            if voices[best].known, let name = voices[best].name {
                voices[best].known = false
                onName?(given, name, true)
            }
        }
        return voices[best].number
    }

    /// The names Meetlint wrote to voice-names.json since the last look: a voice named is remembered (as someone
    /// remembered already, if it is their name), renamed, or forgotten for this meeting when its name is cleared.
    ///
    /// A voice taken for someone remembered, given another name, was someone else: it leaves them (nothing heard of it
    /// goes to them) and becomes who it was named, as any voice named. Only the voices in "renamed" (the user swapped
    /// two names, which were the wrong way round where they are remembered) keep who they are and take the new name.
    private func applyNames() {
        guard let namesFile, let modified = (try? FileManager.default.attributesOfItem(atPath: namesFile))?[.modificationDate] as? Date,
              modified != namesModified else { return }
        namesModified = modified
        guard let data = FileManager.default.contents(atPath: namesFile),
              let file = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        let names = file.compactMapValues { $0 as? String }
        let renamed = Set((file["renamed"] as? [Int]) ?? [])
        var changed = false
        var merged: [Int] = []
        for i in voices.indices {
            guard let number = voices[i].number else { continue }
            let name = names[String(number)]?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            guard name != voices[i].name else { continue }
            changed = true
            if voices[i].stored != nil, !renamed.contains(number) {
                // Taken for someone remembered, and not them: what was heard of it is all that is kept, and they can
                // still be recognized in another voice.
                if let stored = voices[i].stored, let person = voices[i].person, let was = voices[i].name {
                    voices.append(Voice(mean: stored, count: voices[i].storedCount, number: nil, person: person, name: was,
                                        known: true, stored: stored, storedCount: voices[i].storedCount))
                }
                voices[i].person = nil
                voices[i].stored = nil
                voices[i].storedCount = 0
                if voices[i].heardCount > 0 {
                    voices[i].mean = voices[i].heard
                    voices[i].count = voices[i].heardCount
                }
            }
            guard let name else {
                voices[i].person = nil     // not who it was taken for: nothing of this meeting goes to them
                voices[i].name = nil
                onName?(number, nil, false)
                continue
            }
            if voices[i].person == nil {
                if let k = voices.indices.first(where: { voices[$0].known && voices[$0].name == name && !merged.contains($0) }) {
                    // Remembered under this name, not recognized yet: the same person. Their voice so far is kept in the mean.
                    let a = Float(voices[i].count), b = Float(voices[k].count)
                    voices[i].mean = zip(voices[i].mean, voices[k].mean).map { ($0 * a + $1 * b) / (a + b) }
                    voices[i].count += voices[k].count
                    voices[i].person = voices[k].person
                    voices[i].stored = voices[k].stored
                    voices[i].storedCount = voices[k].storedCount
                    merged.append(k)
                } else {
                    voices[i].person = voices.first(where: { $0.number != nil && $0.name == name })?.person ?? UUID().uuidString
                }
            }
            voices[i].name = name
            voices[i].renamed = true
            onName?(number, name, false)
        }
        for k in merged.sorted(by: >) { voices.remove(at: k) }
        if changed { save() }
    }

    /// The lines the user gave to another voice in Meetlint since the last look (voice-fixes.json: "12.3-15.6" to the
    /// voice number, 0 for nobody's), each told once through onFix.
    private func applyFixes() {
        guard let fixesFile, let modified = (try? FileManager.default.attributesOfItem(atPath: fixesFile))?[.modificationDate] as? Date,
              modified != fixesModified else { return }
        fixesModified = modified
        guard let data = FileManager.default.contents(atPath: fixesFile),
              let fixes = (try? JSONSerialization.jsonObject(with: data)) as? [String: Int] else { return }
        for (line, number) in fixes.sorted(by: { $0.key < $1.key }) where fixed[line] != number {
            fixed[line] = number
            onFix?(line, number > 0 ? number : nil, number > 0 ? name(of: number) : nil)
        }
    }

    /// At the end of the meeting: the last names, then what was heard of the named voices, to voices.json.
    func finish() {
        applyNames()
        applyFixes()
        save()
    }

    /// Writes the named voices heard in this meeting to voices.json, keeping everyone else there. One deleted there
    /// during the meeting (in Meetlint's Settings) stays deleted.
    private func save() {
        guard let peopleFile else { return }
        var people = Self.people(at: peopleFile)
        let present = Set(people.compactMap { $0["id"] as? String })
        // Per person: what is remembered of them, plus what was heard of them in this meeting that may be added. A voice
        // the user named counts as theirs; one only recognized, only if it sounds like what is remembered (adaptThreshold).
        var heard: [String: (name: String, renamed: Bool, mean: [Float], count: Int)] = [:]
        for voice in voices where !voice.known {
            guard let id = voice.person, let name = voice.name, voice.heardCount > 0 else { continue }
            if let stored = voice.stored, !voice.renamed {
                let similarity = cosine(stored, voice.heard)
                if ProcessInfo.processInfo.environment["MEETLINT_VOICE_DEBUG"] != nil {
                    FileHandle.standardError.write(Data(String(
                        format: "voices: %@ heard at %.2f of what is remembered (adds at %.2f)\n", name, similarity, adaptThreshold
                    ).utf8))
                }
                guard similarity >= adaptThreshold else { continue }
            }
            var group = heard[id] ?? (name, false, voice.stored ?? [], voice.stored == nil ? 0 : voice.storedCount)
            let a = Float(group.count), b = Float(voice.heardCount)
            group.mean = group.mean.isEmpty ? voice.heard : zip(group.mean, voice.heard).map { ($0 * a + $1 * b) / (a + b) }
            group.count += voice.heardCount
            if voice.renamed { group.name = name; group.renamed = true }
            heard[id] = group
        }
        guard !heard.isEmpty else { return }
        let iso = ISO8601DateFormatter()
        for (id, voice) in heard {
            if loaded.contains(id) && !present.contains(id) { continue }
            let index = people.firstIndex { $0["id"] as? String == id }
            // Renamed in Settings during the meeting and not here: that name stays.
            let name = voice.renamed || index == nil ? voice.name : people[index!]["name"] as? String ?? voice.name
            let person: [String: Any] = ["id": id, "name": name, "embedding": normalized(voice.mean),
                                         "count": min(voice.count, 50), "updated": iso.string(from: Date())]
            if let index { people[index] = person } else { people.append(person) }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["version": 1, "people": people], options: [.prettyPrinted]) else { return }
        let temporary = peopleFile + ".tmp"
        guard FileManager.default.createFile(atPath: temporary, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        if FileManager.default.fileExists(atPath: peopleFile) {
            _ = try? FileManager.default.replaceItemAt(URL(fileURLWithPath: peopleFile), withItemAt: URL(fileURLWithPath: temporary))
        } else {
            try? FileManager.default.moveItem(atPath: temporary, toPath: peopleFile)
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// One recognition pipeline: audio buffers from one source in, transcribed utterances out.
/// `feed` is called from that source's audio thread only.
final class Recognizer: @unchecked Sendable {
    let speaker: String
    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let inputs: AsyncStream<AnalyzerInput>
    private var converter: AVAudioConverter?
    private var audioFile: AVAudioFile?
    private var reader: Task<Void, Error>?
    private(set) var receivedBuffers = 0
    private(set) var peak: Float = 0
    /// --voices, for the "others" source: set before start.
    var voices: Voices?

    init(speaker: String, locale: Locale, format: AVAudioFormat, audioPath: String?) throws {
        self.speaker = speaker
        self.format = format
        transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        if let audioPath {
            try? FileManager.default.createDirectory(
                atPath: (audioPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            // Like --out, never overwrites a file already there.
            guard !FileManager.default.fileExists(atPath: audioPath) else { fail("\(audioPath) exists already") }
            audioFile = try AVAudioFile(
                forWriting: URL(fileURLWithPath: audioPath), settings: format.settings,
                commonFormat: format.commonFormat, interleaved: format.isInterleaved
            )
            print("Saving audio (\(speaker)): \(audioPath)")
        }
    }

    func start(output: Output, showVolatile: Bool, logVolatile: Bool) async throws {
        let transcriber = self.transcriber
        let speaker = self.speaker
        let voices = self.voices
        reader = Task {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                let received = Date().timeIntervalSince(output.started)
                var record: [String: Any] = [
                    "speaker": speaker, "final": result.isFinal, "receivedAt": received,
                    "audioStart": result.range.start.seconds, "audioEnd": result.range.end.seconds, "text": text,
                ]
                guard result.isFinal else {
                    if showVolatile { print("  … \(speaker): \(text)") }
                    if logVolatile { output.write(record: record, line: nil) }
                    continue
                }
                var lowConfidence: [[String: Any]] = []
                for run in result.text.runs {
                    if let confidence = run.transcriptionConfidence, confidence < 0.8 {
                        lowConfidence.append(["text": String(result.text[run.range].characters), "confidence": confidence])
                    }
                }
                record["lowConfidence"] = lowConfidence
                guard let voices else {
                    output.write(record: record, line: String(
                        format: "[%@ %.1f-%.1f recv %.1fs] %@", speaker, result.range.start.seconds, result.range.end.seconds, received, text
                    ))
                    continue
                }
                // --voices: one line per stretch of one voice. Each recognized run (a word or so) has its time, and goes
                // to the piece its middle falls in; a run without a time stays with the one before.
                let telling = Date()
                let pieces = await voices.pieces(start: result.range.start.seconds, end: result.range.end.seconds)
                if ProcessInfo.processInfo.environment["MEETLINT_VOICE_DEBUG"] != nil {
                    FileHandle.standardError.write(Data(String(
                        format: "voices: %.1f s of speech told in %.0f ms\n", result.range.end.seconds - result.range.start.seconds,
                        Date().timeIntervalSince(telling) * 1000
                    ).utf8))
                }
                var parts: [(start: Double, end: Double, voice: Int?, text: String)] = []
                for run in result.text.runs {
                    let words = String(result.text[run.range].characters)
                    var piece = parts.isEmpty ? 0 : -1
                    var a = result.range.start.seconds, b = result.range.end.seconds
                    if let range = run.audioTimeRange {
                        a = range.start.seconds; b = range.end.seconds
                        let middle = (a + b) / 2
                        piece = pieces.firstIndex { middle < $0.end } ?? pieces.count - 1
                    }
                    let voice = piece >= 0 ? pieces[piece].voice : parts.last?.voice
                    if let last = parts.last, piece < 0 || last.voice == voice {
                        parts[parts.count - 1] = (last.start, max(last.end, b), last.voice, last.text + words)
                    } else {
                        parts.append((a, b, voice, words))
                    }
                }
                if parts.isEmpty { parts = [(result.range.start.seconds, result.range.end.seconds, pieces.first?.voice, text)] }
                for part in parts {
                    let words = part.text.trimmingCharacters(in: .whitespaces)
                    guard !words.isEmpty else { continue }
                    var line = record
                    line["text"] = words
                    line["audioStart"] = part.start
                    line["audioEnd"] = part.end
                    if parts.count > 1 { line["lowConfidence"] = lowConfidence.filter { words.contains($0["text"] as? String ?? "\u{0}") } }
                    if let voice = part.voice {
                        line["voice"] = voice
                        if let name = voices.name(of: voice) { line["voiceName"] = name }
                    }
                    output.write(record: line, line: String(
                        format: "[%@ %.1f-%.1f recv %.1fs%@] %@", speaker, part.start, part.end, received,
                        part.voice.map { " voice \($0)" } ?? "", words
                    ))
                }
            }
        }
        try await analyzer.start(inputSequence: inputs)
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        receivedBuffers += 1
        voices?.feed(buffer)
        if converter == nil { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter else { return }
        if let samples = buffer.floatChannelData?[0] {
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(samples[i])) }
        }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, converted.frameLength > 0 {
            try? audioFile?.write(from: converted)
            continuation.yield(AnalyzerInput(buffer: converted))
        }
    }

    /// Call after the audio source has stopped.
    func finish() async throws {
        audioFile = nil  // closes the file
        continuation.finish()
        guard receivedBuffers > 0 else {
            // An analyzer that never received audio does not return from finishing, so leave it and stop reading.
            reader?.cancel()
            return
        }
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reader?.value
        voices?.finish()
    }
}

/// What Ctrl+C does. Until capture starts it ends the process; after that it finalizes the utterances in progress first.
final class StopSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: () -> Void = {
        print("Stopped before capturing anything.")
        exit(0)
    }

    func onStop(_ handler: @escaping () -> Void) {
        lock.lock(); self.handler = handler; lock.unlock()
    }

    func fire() {
        lock.lock(); let handler = self.handler; lock.unlock()
        handler()
    }
}

func sameLocale(_ a: Locale, _ b: Locale) -> Bool {
    a.identifier(.bcp47) == b.identifier(.bcp47)
}

let stoppedDownloading = "Stopped while downloading the speech recognition model. macOS may finish the download on its own; if not, it continues on the next start."

/// MEETLINT_FAKE_MODEL_DOWNLOAD: the lines of a download, without one.
func fakeDownload(localeID: String, failing: Bool, stop: StopSignal) async {
    stop.onStop {
        print(stoppedDownloading)
        exit(0)
    }
    print("Downloading the speech recognition model for \(localeID) (first run only) …")
    for percent in stride(from: 0, through: 100, by: 10) {
        if failing && percent == 50 {
            fail("could not download the speech recognition model for \(localeID): a made-up failure (MEETLINT_FAKE_MODEL_DOWNLOAD=fail)")
        }
        print("Downloading: \(percent)%")
        try? await Task.sleep(for: .seconds(1))
    }
    print("Installed the speech recognition model for \(localeID)")
    stop.onStop {
        print("Stopped before capturing anything.")
        exit(0)
    }
}

/// --release-models: give back every reservation, so that macOS may remove the models.
func releaseModels() async -> Never {
    let reserved = await AssetInventory.reservedLocales
    if reserved.isEmpty {
        print("No speech models are reserved by this tool.")
        exit(0)
    }
    for locale in reserved {
        let released = await AssetInventory.release(reservedLocale: locale)
        print("\(released ? "Released" : "Could not release") the speech model for \(locale.identifier(.bcp47))")
    }
    print("macOS removes them when it needs the space. The next start reserves its language again.")
    exit(0)
}

/// The transcription model is not the one System Settings installs for dictation.
/// It can only be installed through AssetInventory, so download it here on first use.
/// Decide only from the status: SpeechTranscriber.installedLocales can list a locale whose model is gone.
func installModel(for module: SpeechTranscriber, locale: Locale, localeID: String, stop: StopSignal) async throws {
    if let fake = ProcessInfo.processInfo.environment["MEETLINT_FAKE_MODEL_DOWNLOAD"], !fake.isEmpty {
        await fakeDownload(localeID: localeID, failing: fake == "fail", stop: stop)
    }
    if await AssetInventory.status(forModules: [module]) == .installed { return }
    var request = try await AssetInventory.assetInstallationRequest(supporting: [module])
    if request == nil, await AssetInventory.status(forModules: [module]) != .installed {
        // No request although the model is missing: the locale is reserved but its model is gone,
        // or every reservation is taken. Release this locale's reservation and ask again.
        for reserved in await AssetInventory.reservedLocales where sameLocale(reserved, locale) {
            await AssetInventory.release(reservedLocale: reserved)
        }
        request = try await AssetInventory.assetInstallationRequest(supporting: [module])
    }
    guard let request else {
        if await AssetInventory.status(forModules: [module]) == .installed { return }
        let reserved = await AssetInventory.reservedLocales
        var message = "could not download the speech recognition model for \(localeID): macOS did not offer a download."
        if reserved.count >= AssetInventory.maximumReservedLocales {
            let names = reserved.map { $0.identifier(.bcp47) }.joined(separator: ", ")
            message += " This tool already holds the most speech models it can (\(names)); use one of those with --locale."
        } else {
            message += " Try again later, or restart the Mac."
        }
        fail(message)
    }

    print("Downloading the speech recognition model for \(localeID) (first run only) …")
    let progress = request.progress
    let download = Task { try await request.downloadAndInstall() }
    stop.onStop {
        // Ctrl+C during the download: cancel it and end.
        progress.cancel()
        download.cancel()
        print(stoppedDownloading)
        exit(0)
    }
    let report = Task {
        var last = -10   // so that 0% is printed too
        while !Task.isCancelled {
            let percent = Int(progress.fractionCompleted * 100)
            if percent / 10 != last / 10 { print("Downloading: \(percent)%"); last = percent }
            try? await Task.sleep(for: .seconds(1))
        }
    }
    defer { report.cancel() }
    do {
        try await download.value
    } catch {
        fail("could not download the speech recognition model for \(localeID): \(error)")
    }
    stop.onStop {
        print("Stopped before capturing anything.")
        exit(0)
    }
    print("Installed the speech recognition model for \(localeID)")
}

@main
struct MeetingListen {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        umask(0o077)   // transcripts and saved audio are for this user only
        let knownFlags: Set<String> = ["--volatile", "--volatile-log", "--no-mic", "--no-echo-cancellation", "--release-models", "--install-model", "--voices", "--install-voice-model"]
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var iterator = CommandLine.arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            if knownFlags.contains(argument) { flags.insert(String(argument.dropFirst(2))) } else if argument.hasPrefix("--"), let value = iterator.next() {
                options[String(argument.dropFirst(2))] = value
            } else { fail("unknown argument: \(argument)") }
        }
        if flags.contains("release-models") { await releaseModels() }
        if flags.contains("install-voice-model") {
            do { _ = try await Voices.prepare() } catch {
                print("Warning: cannot prepare the voice model (\(error.localizedDescription)).")
                exit(1)
            }
            exit(0)
        }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let outPath = options["out"] ?? "transcripts/\(stamp.string(from: Date())).jsonl"
        let seconds = options["seconds"].flatMap(Double.init)
        // Default: the Mac's language if it is Japanese, English otherwise.
        let localeID = options["locale"] ?? ((Locale.preferredLanguages.first ?? "").hasPrefix("ja") ? "ja-JP" : "en-US")

        // Handle Ctrl+C from the start: until capture begins (for example during the model download) it ends the process.
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        let stop = StopSignal()
        interrupt.setEventHandler { stop.fire() }
        interrupt.resume()

        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            fail("SpeechTranscriber does not support the locale \(localeID)")
        }
        do {
            let probe = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
            try await installModel(for: probe, locale: locale, localeID: localeID, stop: stop)
            if flags.contains("install-model") { exit(0) }
            guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [probe]) else {
                fail("cannot determine the audio format the recognizer accepts")
            }

            try? FileManager.default.createDirectory(
                atPath: (outPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            // A new file only: --out never overwrites something already there.
            let created = open(outPath, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard created >= 0 else { fail("cannot create \(outPath) (it may exist already)") }
            close(created)
            guard let handle = FileHandle(forWritingAtPath: outPath) else { fail("cannot write to \(outPath)") }
            let output = Output(handle: handle)
            let showVolatile = flags.contains("volatile")
            let logVolatile = flags.contains("volatile-log")

            // What plays on the Mac
            let audioPath = options["save-audio"]
            let others = try Recognizer(speaker: "others", locale: locale, format: analyzerFormat, audioPath: audioPath)
            if flags.contains("voices") {
                do {
                    let voices = try await Voices.prepare()
                    // A voice's name, in the log ("Voice 2 is 田中 (named)", for Meetlint and the skills) and in the
                    // transcript, as a record of its own: it holds for every line of that voice in the file, before too.
                    voices.onName = { number, name, known in
                        var record: [String: Any] = ["type": "voiceName", "speaker": "others", "voice": number, "final": true,
                                                     "receivedAt": Date().timeIntervalSince(output.started)]
                        record["name"] = name ?? NSNull()
                        output.write(record: record, line: name.map { "Voice \(number) is \($0) (\(known ? "known voice" : "named"))" }
                            ?? "Voice \(number) has no name")
                    }
                    // A line given to another voice in Meetlint: a record of its own, for the line with that audioStart
                    // and audioEnd (as the log rounds them), and in the log.
                    voices.onFix = { line, number, name in
                        let ends = line.split(separator: "-").compactMap { Double($0) }
                        guard ends.count == 2 else { return }
                        var record: [String: Any] = ["type": "voiceFix", "speaker": "others", "audioStart": ends[0], "audioEnd": ends[1],
                                                     "final": true, "receivedAt": Date().timeIntervalSince(output.started)]
                        record["voice"] = number ?? NSNull()
                        record["voiceName"] = name ?? NSNull()
                        output.write(record: record, line: "Line \(line) is " + (number.map { "voice \($0)" + (name.map { " (\($0))" } ?? "") } ?? "nobody's voice"))
                    }
                    voices.remember(directory: ProcessInfo.processInfo.environment["MEETLINT_DIR"]
                        ?? NSHomeDirectory() + "/.local/share/meetlint")
                    others.voices = voices
                    print("Voices: telling the other participants apart")
                } catch {
                    print("Warning: cannot prepare the voice model (\(error.localizedDescription)). Not telling voices apart.")
                }
            }
            try await others.start(output: output, showVolatile: showVolatile, logVolatile: logVolatile)
            let tap = SystemAudioTap()
            let input = options["input"]
            if let input {
                // --input: an audio file instead of what plays on the Mac, read as fast as it can be recognized.
                let file = try AVAudioFile(forReading: URL(fileURLWithPath: input))
                others.voices?.keepSeconds = Int(Double(file.length) / file.processingFormat.sampleRate) + 60
                print("Reading: \(input) (\(Int(Double(file.length) / file.processingFormat.sampleRate)) s) -> \(analyzerFormat.sampleRate) Hz for recognition (\(localeID))")
                let chunk = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
                while let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk),
                      (try? file.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0 {
                    others.feed(buffer)
                }
            } else {
                tap.start { others.feed($0) }
                print("Capturing: \(tap.format.sampleRate) Hz, \(tap.format.channelCount) ch -> \(analyzerFormat.sampleRate) Hz for recognition (\(localeID))")
            }

            // The microphone
            var me: Recognizer?
            let microphone = MicrophoneCapture()
            if !flags.contains("no-mic") && input == nil {
                if await AVCaptureDevice.requestAccess(for: .audio) {
                    let echoCancellation = !flags.contains("no-echo-cancellation")
                    let micPath = audioPath.map { ($0 as NSString).deletingPathExtension + "-mic." + ($0 as NSString).pathExtension }
                    let recognizer = try Recognizer(speaker: "me", locale: locale, format: analyzerFormat, audioPath: micPath)
                    do {
                        try microphone.start(echoCancellation: echoCancellation) { recognizer.feed($0) }
                        try await recognizer.start(output: output, showVolatile: showVolatile, logVolatile: logVolatile)
                        me = recognizer
                        print("Microphone: on, echo cancellation \(echoCancellation ? "on" : "off")")
                    } catch {
                        microphone.stop()
                        print("Warning: cannot read the microphone (\(error.localizedDescription)). Transcribing only what plays on the Mac.")
                    }
                } else {
                    print("Warning: no Microphone permission for this terminal. Transcribing only what plays on the Mac.")
                }
            } else {
                print("Microphone: off")
            }
            print("Output: \(outPath) (Ctrl+C to stop)")

            // Without the System Audio Recording permission the tap delivers nothing but zeros, and no error.
            // Say so early instead of only when stopping.
            Task {
                try? await Task.sleep(for: .seconds(30))
                if others.peak == 0 {
                    print("Warning: no sound from the Mac in the first 30 seconds. If something is playing, the System Audio Recording permission is probably missing.")
                }
            }

            let (stops, stopContinuation) = AsyncStream<Void>.makeStream()
            stop.onStop { stopContinuation.yield() }
            if let seconds {
                Task { try? await Task.sleep(for: .seconds(seconds)); stopContinuation.yield() }
            }
            if input == nil {
                for await _ in stops { break }
            }

            if input == nil { tap.stop() }
            if me != nil { microphone.stop() }
            try await others.finish()
            try await me?.finish()
            output.close()

            var levels = [String(format: "others %.3f", others.peak)]
            if let me { levels.append(String(format: "me %.3f", me.peak)) }
            var note = ""
            if others.receivedBuffers == 0 {
                note = " (nothing played on the Mac, or the System Audio Recording permission is missing)"
            }
            print("Stopped. Peak input level: " + levels.joined(separator: ", ") + note)
        } catch {
            fail("\(type(of: error)): \(error)")
        }
    }
}
