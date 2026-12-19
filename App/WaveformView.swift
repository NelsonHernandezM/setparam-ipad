import SwiftUI
import OtoCore

/// Zoom y desplazamiento horizontal compartidos entre la forma de onda y la barra de herramientas.
final class Viewport: ObservableObject {
    @Published var pps: Double = 0       // píxeles por segundo; 0 = ajustar al ancho (showWhole)
    @Published var scroll: Double = 0    // segundos en el borde izquierdo
    var width: Double = 1
    var duration: Double = 0

    var fitPPS: Double { width / max(duration, 0.001) }
    var effective: Double { max(fitPPS, pps == 0 ? fitPPS : pps) }

    func fit() { pps = 0; scroll = 0 }

    func zoom(by factor: Double, anchorX: Double? = nil) {
        let old = effective
        let ax = anchorX ?? width / 2
        let anchorSec = scroll + ax / old
        let new = min(max(fitPPS, old * factor), 400_000)
        pps = new
        scroll = clampScroll(anchorSec - ax / new)
    }

    func clampScroll(_ s: Double) -> Double {
        max(0, min(s, max(0, duration - width / effective)))
    }
}

private let markerLabelY: [ParamKind: CGFloat] = [.S: 12, .E: 12, .O: 30, .P: 48, .C: 66]

private func markerColor(_ k: ParamKind) -> Color {
    switch k {
    case .S: return Color(red: 0.376, green: 0, blue: 0.376)
    case .E: return Color(red: 0, green: 0, blue: 0.376)
    case .O: return Color(red: 0, green: 0.81, blue: 0)
    case .P: return .red
    case .C: return Color(red: 0.5, green: 0.5, blue: 1.0)
    }
}

private func markerName(_ k: ParamKind) -> String {
    switch k {
    case .S: return "Left Blank"
    case .O: return "Overlap"
    case .P: return "Preutterance"
    case .C: return "Consonant"
    case .E: return "Right Blank"
    }
}

struct WaveformView: View {
    @ObservedObject var model: BankModel
    @ObservedObject var vp: Viewport


    private let rulerH: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: !model.isPlaying)) { _ in
                Canvas { ctx, size in
                    draw(&ctx, size: size)
                }
            }
            .modifier(MarkerGestures(model: model, vp: vp, labels: true))
            .onAppear { sync(geo.size) }
            .onChange(of: geo.size) { sync($0) }
            .onChange(of: model.sound?.samples.count) { _ in
                vp.duration = model.sound?.duration ?? 0
                if model.prefs.showWhole { vp.fit() } else { vp.scroll = vp.clampScroll(0) }
            }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.5)))
    }

    private func sync(_ size: CGSize) {
        vp.width = Double(size.width)
        vp.duration = model.sound?.duration ?? 0
        vp.scroll = vp.clampScroll(vp.scroll)
    }

    // MARK: dibujo

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        let waveH = size.height - rulerH
        guard waveH > 10 else { return }
        let eff = vp.effective
        let sc = vp.scroll
        func X(_ sec: Double) -> CGFloat { CGFloat((sec - sc) * eff) }

        guard let sound = model.sound else {
            ctx.draw(Text(model.loading ? "Cargando…" : "Sin wav").foregroundColor(.gray),
                     at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }

        // zonas: Left Blank (verde), Right Blank (amarillo), Consonant (azul)
        if let r = model.row {
            let xs = X(r.s.S), xe = X(r.s.E), xc = X(r.s.C)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: max(0, min(xs, size.width)), height: waveH)),
                     with: .color(Color(red: 0.627, green: 1, blue: 0.627).opacity(0.55)))
            if xe < size.width {
                ctx.fill(Path(CGRect(x: max(0, xe), y: 0, width: size.width - max(0, xe), height: waveH)),
                         with: .color(Color(red: 1, green: 1, blue: 0.627).opacity(0.7)))
            }
            let cx0 = max(0, xs), cx1 = min(size.width, xc)
            if cx1 > cx0 {
                ctx.fill(Path(CGRect(x: cx0, y: 60, width: cx1 - cx0, height: waveH - 60)),
                         with: .color(Color(red: 0.5, green: 0.5, blue: 1).opacity(0.25)))
            }
        }

        // forma de onda: un bucket por píxel
        let n = max(1, Int(size.width))
        let s0 = Int(sc * sound.sampleRate)
        let s1 = Int((sc + Double(size.width) / eff) * sound.sampleRate)
        let peaks = sound.pyramid.peaks(from: s0, to: s1, buckets: n)
        let mid = waveH / 2
        var wave = Path()
        for (i, p) in peaks.enumerated() {
            let x = CGFloat(i) + 0.5
            let y0 = mid - CGFloat(min(1, p.max)) * mid
            let y1 = mid - CGFloat(max(-1, p.min)) * mid
            wave.move(to: CGPoint(x: x, y: y0))
            wave.addLine(to: CGPoint(x: x, y: max(y1, y0 + 1)))
        }
        ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: mid)); $0.addLine(to: CGPoint(x: size.width, y: mid)) },
                   with: .color(.gray.opacity(0.5)), lineWidth: 0.5)
        ctx.stroke(wave, with: .color(.black), lineWidth: 1)

        // marcadores
        if let r = model.row {
            for k in ParamKind.allCases {
                let x = X(r.s[k])
                guard x > -120, x < size.width + 4 else { continue }
                let ly = markerLabelY[k] ?? 12
                let col = markerColor(k)
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: ly)); $0.addLine(to: CGPoint(x: x, y: waveH)) },
                           with: .color(col), lineWidth: 1.5)
                ctx.draw(Text(markerName(k)).font(.system(size: 12, weight: .semibold)).foregroundColor(col),
                         at: CGPoint(x: x + 4, y: ly), anchor: .leading)
            }
        }

        // regla de tiempo
        drawRuler(&ctx, size: size, top: waveH, eff: eff, sc: sc)

        // cursor de reproducción
        if model.isPlaying, let t = model.player.currentTime() {
            let x = X(t)
            ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: waveH)) },
                       with: .color(Color(red: 1, green: 0.5, blue: 0)), lineWidth: 2)
        }
    }

    private func drawRuler(_ ctx: inout GraphicsContext, size: CGSize, top: CGFloat, eff: Double, sc: Double) {
        ctx.fill(Path(CGRect(x: 0, y: top, width: size.width, height: rulerH)), with: .color(Color(white: 0.93)))
        let steps: [Double] = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 30, 60]
        let step = steps.first { $0 * eff >= 70 } ?? 60
        var t = (sc / step).rounded(.down) * step
        let endT = sc + Double(size.width) / eff
        while t <= endT + step {
            let x = CGFloat((t - sc) * eff)
            if x >= 0 && x <= size.width {
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: top)); $0.addLine(to: CGPoint(x: x, y: top + 6)) },
                           with: .color(.gray), lineWidth: 1)
                let label = step < 1 ? String(format: "%.0f ms", t * 1000) : String(format: "%.1f s", t)
                ctx.draw(Text(label).font(.system(size: 10)).foregroundColor(.gray),
                         at: CGPoint(x: x + 3, y: top + 13), anchor: .leading)
            }
            t += step
        }
    }
}

/// Arrastre de marcadores, desplazamiento, clic para reproducir y zoom por pellizco. Se usa en la onda y en los paneles.
struct MarkerGestures: ViewModifier {
    @ObservedObject var model: BankModel
    @ObservedObject var vp: Viewport
    let labels: Bool
    private struct DragState {
        var kind: ParamKind?
        var markerSec: Double
        var startX: CGFloat
        var startScroll: Double
    }
    @State private var drag: DragState? = nil
    @State private var pinchStart: Double? = nil
    @State private var pinchAnchor: Double = 0

    func body(content: Content) -> some View {
        content.contentShape(Rectangle()).gesture(dragGesture).simultaneousGesture(pinchGesture)
    }

    
    private func hitMarker(at p: CGPoint) -> (ParamKind, Double)? {
        guard let r = model.row else { return nil }
        let lock = model.prefs.lockOthers
        let eff = vp.effective
        var best: (ParamKind, Double, CGFloat)? = nil
        for k in ParamKind.allCases {
            if lock && k != .S { continue }
            let x = CGFloat((r.s[k] - vp.scroll) * eff)
            let dx = abs(x - p.x)
            // etiquetas a la derecha del marcador; zona táctil de ±28 pt y a la altura de su etiqueta
            let labelDX = p.x - x
            let near = dx <= 28 || (labels && labelDX > 0 && labelDX < 90 && abs(p.y - (markerLabelY[k] ?? 12)) < 12)
            guard near else { continue }
            let score = dx + (labels ? 0.6 * abs(p.y - (markerLabelY[k] ?? 12)) / 4 : 0)
            if best == nil || score < best!.2 { best = (k, r.s[k], score) }
        }
        return best.map { ($0.0, $0.1) }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                var d = drag
                if d == nil {
                    if let hit = hitMarker(at: v.startLocation) {
                        model.beginDrag()
                        d = DragState(kind: hit.0, markerSec: hit.1, startX: v.startLocation.x, startScroll: vp.scroll)
                    } else if model.prefs.timingAdjMode && !model.prefs.lockOthers && model.row != nil {
                        // modo de ajuste de timing: el toque es como mantener F3 (Preutterance sigue al dedo)
                        model.beginDrag()
                        let sec = vp.scroll + Double(v.startLocation.x) / vp.effective
                        d = DragState(kind: .P, markerSec: sec, startX: v.startLocation.x, startScroll: vp.scroll)
                    } else {
                        d = DragState(kind: nil, markerSec: 0, startX: v.startLocation.x, startScroll: vp.scroll)
                    }
                    drag = d
                }
                guard let st = d else { return }
                let eff = vp.effective
                if let k = st.kind {
                    model.drag(k, toSeconds: st.markerSec + Double(v.location.x - st.startX) / eff)
                } else {
                    vp.scroll = vp.clampScroll(st.startScroll - Double(v.location.x - st.startX) / eff)
                }
            }
            .onEnded { v in
                defer { drag = nil }
                guard let st = drag else { return }
                if let k = st.kind {
                    model.endDrag(k)
                } else if abs(v.translation.width) < 6 && abs(v.translation.height) < 6 {
                    model.clickPlay(at: vp.scroll + Double(v.location.x) / vp.effective)
                }
            }
    }

    private var pinchGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                if pinchStart == nil {
                    pinchStart = vp.effective
                    pinchAnchor = vp.scroll + (vp.width / 2) / vp.effective
                }
                let new = min(max(vp.fitPPS, (pinchStart ?? 1) * Double(scale)), 400_000)
                vp.pps = new
                vp.scroll = vp.clampScroll(pinchAnchor - (vp.width / 2) / new)
            }
            .onEnded { _ in pinchStart = nil }
    }
}
