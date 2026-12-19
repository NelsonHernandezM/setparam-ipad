import Foundation

/// Orden de los botones de la barra superior. Se guarda solo la lista de ids; si faltan o sobran ids
/// (por ejemplo tras actualizar la app) se completa con el orden por defecto.
public enum ToolbarLayout {
    public static let defaultOrder: [String] = [
        "open", "recents", "save", "edit", "tools", "lock", "hide", "undo", "redo",
        "play", "range", "f8", "prev", "next", "zoomOut", "zoomIn", "fit", "settings"
    ]

    public static func resolve(_ saved: [String]) -> [String] {
        var seen = Set<String>()
        var out = saved.filter { defaultOrder.contains($0) && seen.insert($0).inserted }
        for id in defaultOrder where !seen.contains(id) { out.append(id) }
        return out
    }
}
