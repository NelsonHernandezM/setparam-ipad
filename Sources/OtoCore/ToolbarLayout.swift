import Foundation

/// Orden de los botones de la barra superior. Se guarda solo la lista de ids; si faltan o sobran ids
/// (por ejemplo tras actualizar la app) se completa con el orden por defecto.
public enum ToolbarLayout {
    public static let defaultOrder: [String] = [
        "open", "recents", "save", "edit", "tools", "lock", "hide", "undo", "redo",
        "play", "volume", "range", "f8", "prev", "next", "zoomOut", "zoomIn", "fit", "settings"
    ]

    public static func resolve(_ saved: [String]) -> [String] {
        var seen = Set<String>()
        var out = saved.filter { defaultOrder.contains($0) && seen.insert($0).inserted }
        for id in defaultOrder where !seen.contains(id) { out.append(id) }
        return out
    }

    /// Ganancia lineal para escuchar: dB -> factor, limitada a 0...24 dB.
    public static func gain(db: Double) -> Float { Float(pow(10, min(24, max(0, db)) / 20)) }

    /// Aplica la ganancia a una copia, con un limitador suave por encima de 0,9 para no recortar de golpe.
    public static func applyGain(_ x: [Float], _ g: Float) -> [Float] {
        guard g != 1 else { return x }
        return x.map { v in
            let y = v * g
            let a = abs(y)
            guard a > 0.9 else { return y }
            let l = 0.9 + 0.1 * Float(tanh(Double((a - 0.9) / 0.1)))
            return y < 0 ? -l : l
        }
    }
}
