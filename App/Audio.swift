import Foundation
import AVFoundation
import OtoCore

/// Wav ya cargado: muestras mono (promedio de canales) + pirámide para dibujar.
final class LoadedSound: @unchecked Sendable {
    let samples: [Float]
    let sampleRate: Double
    let pyramid: WaveformPyramid
    var duration: Double { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }

    init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.pyramid = WaveformPyramid(samples: samples)
    }
}

enum WavLoader {
    /// Se llama desde un hilo en segundo plano.
    static func load(url: URL) throws -> LoadedSound {
        let file = try AVAudioFile(forReading: url)
        let fmt = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames) else {
            return LoadedSound(samples: [], sampleRate: fmt.sampleRate)
        }
        try file.read(into: buf)
        let n = Int(buf.frameLength)
        let ch = Int(fmt.channelCount)
        var out = [Float](repeating: 0, count: n)
        guard let data = buf.floatChannelData else { return LoadedSound(samples: out, sampleRate: fmt.sampleRate) }
        if ch == 1 {
            out.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: data[0], count: n) }
        } else {
            let inv = 1.0 / Float(ch)
            for c in 0..<ch {
                let p = data[c]
                for i in 0..<n { out[i] += p[i] * inv }
            }
        }
        return LoadedSound(samples: out, sampleRate: fmt.sampleRate)
    }
}

/// Reproduce tramos del wav con AVAudioEngine. El tiempo devuelto ya descuenta la latencia de salida,
/// de modo que el cursor coincide con lo que se oye.
final class AudioPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var connectedRate: Double = 0
    private var token = 0
    private var playing = false
    private var startSec = 0.0
    private var endSec = 0.0
    /// Convierte el tiempo de la pista reproducida a tiempo del archivo (F8). nil = identidad.
    var mapTime: ((Double) -> Double?)?

    init() { engine.attach(node) }

    var isPlaying: Bool { playing }

    private func prepare(rate: Double) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: PrefsStore.load().mixWithOthers ? [.mixWithOthers] : [])
        try session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        if connectedRate != rate {
            if engine.isRunning { engine.stop() }
            let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: engine.mainMixerNode, format: fmt)
            connectedRate = rate
        }
        if !engine.isRunning { try engine.start() }
    }

    /// Reproduce las muestras [a, b). `completion` se llama en el hilo principal al terminar de forma natural.
    func play(_ sound: LoadedSound, from a: Int, to b: Int, completion: @escaping () -> Void) {
        mapTime = nil
        play(samples: sound.samples, rate: sound.sampleRate, from: a, to: b, completion: completion)
    }

    func play(samples: [Float], rate: Double, from a: Int, to b: Int, completion: @escaping () -> Void) {
        stop()
        let n = b - a
        guard n > 0, a >= 0, b <= samples.count else { return }
        do { try prepare(rate: rate) } catch { return }
        let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)) else { return }
        buf.frameLength = AVAudioFrameCount(n)
        let g = ToolbarLayout.gain(db: PrefsStore.load().playbackGainDB)
        let slice = ToolbarLayout.applyGain(Array(samples[a..<b]), g)   // copia: el wav y el análisis no cambian
        slice.withUnsafeBufferPointer { src in
            buf.floatChannelData![0].update(from: src.baseAddress!, count: n)
        }
        token += 1
        let t = token
        startSec = Double(a) / rate
        endSec = Double(b) / rate
        playing = true
        node.scheduleBuffer(buf, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.token == t else { return }
                self.playing = false
                completion()
            }
        }
        node.play()
    }

    func stop() {
        token += 1
        if playing { node.stop() }
        playing = false
    }

    /// Posición actual en segundos dentro del archivo, o nil si no suena.
    func currentTime() -> Double? {
        guard playing, let nt = node.lastRenderTime, let pt = node.playerTime(forNodeTime: nt), pt.sampleRate > 0 else { return nil }
        let played = Double(pt.sampleTime) / pt.sampleRate
        let latency = AVAudioSession.sharedInstance().outputLatency
        let t = min(endSec, startSec + max(0, played - latency))
        if let m = mapTime { return m(t) }
        return t
    }
}
