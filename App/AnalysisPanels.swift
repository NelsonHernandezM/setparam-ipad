import SwiftUI
import OtoCore
import CoreGraphics

/// Resultados de análisis del wav actual. Se recalculan en segundo plano al cambiar de wav o de ajustes.
@MainActor
final class AnalysisStore: ObservableObject {
    @Published var specImage: CGImage? = nil
    @Published var specSeconds: Double = 0
    @Published var specMaxHz: Double = 0
    @Published var power: Analysis.Track? = nil
    @Published var f0: Analysis.Track? = nil
    @Published var busy = false
    private var key = ""
    private var generation = 0

    func update(sound: LoadedSound?, prefs p: Preferences, id: String) {
        guard let sound, !sound.samples.isEmpty, p.showSpec || p.showPow || p.showF0 else {
            specImage = nil; power = nil; f0 = nil; key = ""; busy = false; return
        }
        var k = "\(id)|\(sound.samples.count)"
        if p.showSpec { k += "|S\(p.specTopFreq),\(p.specFFTLen),\(p.specWinLen),\(p.specWindow),\(p.specPreemph),\(p.specColorMap),\(p.specContrast),\(p.specBrightness)" }
        if p.showPow { k += "|P\(p.powFrameLength),\(p.powWindow),\(p.powPreemph),\(p.powWindowLength)" }
        if p.showF0 { k += "|F\(p.f0FrameLength),\(p.f0WindowLength),\(p.f0Max),\(p.f0Min)" }
        guard k != key else { return }
        key = k
        generation += 1
        let gen = generation
        busy = true
        let x = sound.samples, rate = sound.sampleRate
        Task.detached(priority: .utility) {
            var img: CGImage? = nil
            var maxHz = 0.0
            var secs = 0.0
            if p.showSpec {
                let hop = max(1, Int(rate * 0.002))
                if let sp = Analysis.spectrogram(x, rate: rate, fftLen: p.specFFTLen, winLen: p.specWinLen,
                                                 window: Analysis.kind(p.specWindow), preemph: p.specPreemph,
                                                 topFreq: Double(p.specTopFreq), hop: hop) {
                    img = AnalysisStore.makeImage(sp, colored: p.specColorMap != "grey", contrast: p.specContrast, brightness: p.specBrightness)
                    maxHz = Double(sp.bins) * sp.binHz
                    secs = Double(sp.frames * sp.hop) / rate
                }
            }
            let pw = p.showPow ? Analysis.power(x, rate: rate, frameLength: p.powFrameLength, windowLength: p.powWindowLength,
                                                window: Analysis.kind(p.powWindow), preemph: p.powPreemph) : nil
            let f = p.showF0 ? Analysis.f0(x, rate: rate, frameLength: p.f0FrameLength, windowLength: p.f0WindowLength,
                                           fmin: p.f0Min, fmax: p.f0Max) : nil
            await MainActor.run {
                guard gen == self.generation else { return }
                self.specImage = img; self.specSeconds = secs; self.specMaxHz = maxHz
                self.power = pw; self.f0 = f
                self.busy = false
            }
        }
    }

    nonisolated static func makeImage(_ sp: Analysis.Spectrogram, colored: Bool, contrast: Int, brightness: Int) -> CGImage? {
        let w = sp.frames, h = sp.bins
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for f in 0..<w {
            for b in 0..<h {
                let v = Analysis.specIntensity(db: sp.db[f * h + b], maxDB: sp.maxDB, contrast: contrast, brightness: brightness)
                let o = ((h - 1 - b) * w + f) * 4
                if colored {
                    px[o] = UInt8(255 * min(1, max(0, 2 * v - 0.5)))
                    px[o + 1] = UInt8(255 * min(1, max(0, 2 - 2 * abs(2 * v - 1.2))))
                    px[o + 2] = UInt8(255 * min(1, max(0, 1.5 - 2 * v)))
                } else {
                    let g = UInt8(255 * (1 - v))      // más energía = más oscuro, como el espectrograma de Snack
                    px[o] = g; px[o + 1] = g; px[o + 2] = g
                }
                px[o + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Paneles bajo la forma de onda: comparten escala horizontal (Viewport) y marcadores con ella.
struct AnalysisPanels: View {
    @ObservedObject var model: BankModel
    @ObservedObject var vp: Viewport
    @StateObject private var store = AnalysisStore()

    var body: some View {
        VStack(spacing: 2) {
            if model.prefs.showSpec { panel(height: 110) { ctx, size in drawSpec(&ctx, size) } }
            if model.prefs.showPow { panel(height: 60) { ctx, size in drawPower(&ctx, size) } }
            if model.prefs.showF0 { panel(height: 80) { ctx, size in drawF0(&ctx, size) } }
        }
        .onAppear { refresh() }
        .onChange(of: model.selected) { _ in refresh() }
        .onChange(of: model.sound?.samples.count) { _ in refresh() }
        .onChange(of: model.prefs) { _ in refresh() }
    }

    private func refresh() {
        store.update(sound: model.sound, prefs: model.prefs, id: "\(model.folderName)|\(model.selected ?? -1)")
    }

    private func panel(height: CGFloat, _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        TimelineView(.animation(paused: !model.isPlaying)) { _ in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                draw(&ctx, size)
                drawMarkers(&ctx, size)
                if model.isPlaying, let t = model.player.currentTime() {
                    let x = (t - vp.scroll) * vp.effective
                    ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                               with: .color(Color(red: 1, green: 0.5, blue: 0)), lineWidth: 2)
                }
            }
        }
        .frame(height: height)
        .modifier(MarkerGestures(model: model, vp: vp, labels: false))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.gray.opacity(0.5)))
        .overlay(alignment: .topLeading) { if store.busy { ProgressView().scaleEffect(0.6).padding(4) } }
    }

    private func drawMarkers(_ ctx: inout GraphicsContext, _ size: CGSize) {
        guard let r = model.row else { return }
        let eff = vp.effective
        let colors: [ParamKind: Color] = [.S: Color(red: 0.376, green: 0, blue: 0.376), .E: Color(red: 0, green: 0, blue: 0.376),
                                          .O: Color(red: 0, green: 0.81, blue: 0), .P: .red, .C: Color(red: 0.5, green: 0.5, blue: 1)]
        for k in ParamKind.allCases {
            let x = (r.s[k] - vp.scroll) * eff
            guard x >= -1, x <= size.width + 1 else { continue }
            ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                       with: .color(colors[k] ?? .gray), lineWidth: 1)
        }
    }

    private func drawSpec(_ ctx: inout GraphicsContext, _ size: CGSize) {
        guard let img = store.specImage else { return }
        let eff = vp.effective
        let rect = CGRect(x: -vp.scroll * eff, y: 0, width: store.specSeconds * eff, height: size.height)
        ctx.draw(Image(decorative: img, scale: 1), in: rect)
        ctx.draw(Text("\(Int(store.specMaxHz)) Hz").font(.system(size: 10)).foregroundColor(.gray),
                 at: CGPoint(x: size.width - 4, y: 8), anchor: .trailing)
    }

    private func drawPower(_ ctx: inout GraphicsContext, _ size: CGSize) {
        guard let t = store.power else { return }
        let eff = vp.effective
        let vals = t.values.compactMap { $0 }
        guard let hi = vals.max(), let lo = vals.min() else { return }
        let top = max(hi, lo + 20)
        let first = max(0, Int(vp.scroll / t.step) - 1)
        let last = min(t.values.count - 1, Int((vp.scroll + Double(size.width) / eff) / t.step) + 1)
        guard first <= last else { return }
        var path = Path()
        var started = false
        for i in first...last {
            guard let v = t.values[i] else { continue }
            let x = (Double(i) * t.step - vp.scroll) * eff
            let y = Double(size.height) * (1 - (v - lo) / (top - lo)) * 0.9 + 3
            if started { path.addLine(to: CGPoint(x: x, y: y)) } else { path.move(to: CGPoint(x: x, y: y)); started = true }
        }
        ctx.stroke(path, with: .color(Color(red: 0, green: 0.4, blue: 0.8)), lineWidth: 1.5)
        ctx.draw(Text("\(Int(top)) dB").font(.system(size: 10)).foregroundColor(.gray),
                 at: CGPoint(x: size.width - 4, y: 8), anchor: .trailing)
    }

    private func drawF0(_ ctx: inout GraphicsContext, _ size: CGSize) {
        guard let t = store.f0 else { return }
        let p = model.prefs
        let eff = vp.effective
        let first = max(0, Int(vp.scroll / t.step) - 1)
        let last = min(t.values.count - 1, Int((vp.scroll + Double(size.width) / eff) / t.step) + 1)
        guard first <= last else { return }
        for i in first...last {
            guard let hz = t.values[i] else { continue }
            let pos = Analysis.f0Position(hz, unit: p.f0Unit, showMin: p.f0ShowMin, showMax: p.f0ShowMax)
            guard pos >= 0, pos <= 1 else { continue }
            let x = (Double(i) * t.step - vp.scroll) * eff
            let y = Double(size.height) * (1 - pos) * 0.92 + 3
            ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(Color(red: 0.8, green: 0.1, blue: 0.1)))
        }
        ctx.draw(Text("\(Int(p.f0ShowMax)) Hz").font(.system(size: 10)).foregroundColor(.gray),
                 at: CGPoint(x: size.width - 4, y: 8), anchor: .trailing)
        ctx.draw(Text("\(Int(p.f0ShowMin)) Hz").font(.system(size: 10)).foregroundColor(.gray),
                 at: CGPoint(x: size.width - 4, y: size.height - 8), anchor: .trailing)
    }
}
