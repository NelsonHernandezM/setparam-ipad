import Foundation

/// Recuerda en qué fila se estaba al guardar, para volver a ella al reabrir la carpeta.
extension BankModel {
    private static let positionKey = "lastSavedPosition"

    func rememberPosition() {
        guard let f = folderURL, let s = selected, infos.indices.contains(s) else { return }
        var all = UserDefaults.standard.dictionary(forKey: Self.positionKey) as? [String: [String: Any]] ?? [:]
        all[f.path] = ["index": s, "wav": infos[s].wav, "alias": infos[s].alias]
        UserDefaults.standard.set(all, forKey: Self.positionKey)
    }

    /// Fila a seleccionar al abrir: la misma entrada (wav + alias) si existe; si no, el mismo wav; si no, el mismo índice.
    func restoredIndex() -> Int {
        guard !infos.isEmpty else { return 0 }
        guard let f = folderURL,
              let all = UserDefaults.standard.dictionary(forKey: Self.positionKey) as? [String: [String: Any]],
              let p = all[f.path], let wav = p["wav"] as? String, let alias = p["alias"] as? String else { return 0 }
        let idx = p["index"] as? Int ?? 0
        if infos.indices.contains(idx), infos[idx].wav == wav, infos[idx].alias == alias { return idx }
        if let i = infos.firstIndex(where: { $0.wav == wav && $0.alias == alias }) { return i }
        if let i = infos.firstIndex(where: { $0.wav == wav }) { return i }
        return min(max(0, idx), infos.count - 1)
    }
}
