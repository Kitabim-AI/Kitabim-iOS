import Foundation
import Combine
import AVFoundation

@MainActor final class NativeAudio: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var playing = false
    @Published var error: String?
    @Published var duration: Double = 0
    @Published var position: Double = 0
    @Published var rate: Float = 1 { didSet { player?.rate = rate } }
    private var player: AVAudioPlayer?
    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var task: Task<Void, Never>?
    private var pending = 0
    private var generation = UUID()
    func stop() {
        generation = UUID(); task?.cancel(); task = nil
        player?.stop(); player = nil; node?.stop(); engine?.stop(); node = nil; engine = nil
        pending = 0; playing = false; duration = 0; position = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func seek(_ value: Double) { player?.currentTime = value; position = value }
    func play(messageID: String?, evalID: Int?) {
        stop(); error = nil; playing = true
        let generation = generation
        task = Task {
            do {
                var body: [String: APIValue] = [:]
                if let messageID { body["messageId"] = .string(messageID) }
                else if let evalID { body["evalId"] = .number(Double(evalID)) }
                else { throw ConnectionError.configuration("No audio is available for this answer.") }
                let quota = try await NativeServices.value("tts/usage")
                // Cached playback may still be allowed at the daily limit; let the endpoint decide.
                _ = quota
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                let (bytes, response) = try await NativeConnection.shared.stream("tts/answer", body: APIValue.body(body), accept: "audio/mpeg, audio/pcm")
                let mime = response.mimeType ?? ""
                if mime == "audio/mpeg" {
                    var data = Data()
                    for try await byte in bytes {
                        try Task.checkCancellation(); data.append(byte)
                        guard data.count <= 64 * 1024 * 1024 else { throw ConnectionError.configuration("Audio is too large to buffer.") }
                    }
                    try Task.checkCancellation()
                    let player = try AVAudioPlayer(data: data)
                    self.player = player; player.delegate = self; player.enableRate = true; player.rate = rate
                    duration = player.duration; player.prepareToPlay()
                    guard player.play() else { throw ConnectionError.invalidResponse }
                    while !Task.isCancelled && player.isPlaying {
                        position = player.currentTime; try await Task.sleep(for: .milliseconds(200))
                    }
                } else if mime == "audio/pcm" {
                    let sampleRate = Double(response.value(forHTTPHeaderField: "X-TTS-Sample-Rate") ?? "24000") ?? 24000
                    guard sampleRate >= 8000 && sampleRate <= 96000, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { throw ConnectionError.invalidResponse }
                    let engine = AVAudioEngine(), node = AVAudioPlayerNode()
                    self.engine = engine; self.node = node; engine.attach(node); engine.connect(node, to: engine.mainMixerNode, format: format)
                    try engine.start(); node.play()
                    var chunk = [UInt8](); chunk.reserveCapacity(4800)
                    for try await byte in bytes {
                        try Task.checkCancellation(); chunk.append(byte)
                        if chunk.count >= 4800 { try await schedule(chunk, format: format, node: node, generation: generation); chunk.removeAll(keepingCapacity: true) }
                    }
                    guard chunk.count % 2 == 0 else { throw ConnectionError.configuration("Audio stream ended mid-sample.") }
                    if !chunk.isEmpty { try await schedule(chunk, format: format, node: node, generation: generation) }
                    while pending > 0 { try Task.checkCancellation(); try await Task.sleep(for: .milliseconds(40)) }
                } else { throw ConnectionError.configuration("Unsupported audio format: \(mime)") }
                if self.generation == generation { stop() }
            } catch is CancellationError {} catch {
                if self.generation == generation { stop(); self.error = error.localizedDescription }
            }
        }
    }
    private func schedule(_ bytes: [UInt8], format: AVAudioFormat, node: AVAudioPlayerNode, generation: UUID) async throws {
        while pending >= 12 { try Task.checkCancellation(); try await Task.sleep(for: .milliseconds(30)) }
        try Task.checkCancellation()
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(bytes.count / 2)), let samples = buffer.floatChannelData?[0] else { throw ConnectionError.invalidResponse }
        buffer.frameLength = buffer.frameCapacity
        for index in 0..<Int(buffer.frameLength) {
            let value = UInt16(bytes[index * 2]) | (UInt16(bytes[index * 2 + 1]) << 8)
            samples[index] = Float(Int16(bitPattern: value)) / 32768
        }
        pending += 1
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in if let self, self.generation == generation { self.pending = max(0, self.pending - 1) } }
        }
    }
}
    