import SwiftUI
import OtoCore

/// Ajustes (menú Options de SetParam). Cada opción conserva el texto y semántica del original.
struct SettingsView: View {
    @ObservedObject var model: BankModel
    @Environment(\.dismiss) private var dismiss

    private let posNames: [(PlayPos, String)] = [
        (.fileHead, "File head"), (.S, "Left Blank"), (.O, "Overlap"), (.P, "Preutterance"),
        (.C, "Consonant"), (.E, "Right Blank"), (.fileTail, "File end"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                editing
                playback
                uttTiming
                audioSection
                files
                view
                analysis
                Section {
                    Button("Restaurar valores por defecto de la app", role: .destructive) { model.prefs = Preferences() }
                    Text("Por defecto: reproducción = Ctrl+F5, Right Blank desde Left Blank y posiciones relativas al mover Left Blank. El resto, valores originales de SetParam 4.0-b170506.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Ajustes")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } } }
        }
    }

    // MARK: edición

    private var editing: some View {
        Section("Edición") {
            Picker("When left blank is modified,", selection: $model.prefs.setS) {
                Text("other parameters are modified accordingly to keep relative positions.").tag(0)
                Text("other parameters keep their positions in the wav file.").tag(1)
            }
            Picker("Notation of Right Blank Parameter", selection: Binding(
                get: { model.effectiveSetE }, set: { model.requestSetE($0) })) {
                Text("From the Left Blank (negative value, UTAU v0.2.45beta and later)").tag(-1)
                Text("From the End of File (positive value, UTAU v0.2.43 and before)").tag(1)
            }
            Picker("When preutterance is modified,", selection: $model.prefs.setP) {
                Text("other parameters are modified accordingly to keep relative positions.").tag(0)
                Text("other parameters keep their positions in the wav file.").tag(1)
            }
            Toggle("Overlap value can be negative.", isOn: $model.prefs.minusO)
            Toggle("Unconstrained editing of right and left blank", isOn: $model.prefs.blankBroom)
            Toggle("Partial play by click", isOn: $model.prefs.clickPlayRangeMode)
            Toggle("Utterance Timing Adjustment Mode (un toque sobre la onda mueve Preutterance)", isOn: Binding(
                get: { model.prefs.timingAdjMode },
                set: { model.prefs.timingAdjMode = $0; if $0 { model.prefs.clickPlayRangeMode = false } }))
            Picker("Auto Focus", selection: $model.prefs.autoFocus) {
                ForEach(["S", "O", "P", "C", "E", "none"], id: \.self) { Text($0 == "none" ? "None" : $0).tag($0) }
            }
        }
    }

    // MARK: reproducción

    private var playback: some View {
        Section("Reproducción") {
            Picker("Modo de reproducción por defecto (botón Reproducir y Espacio)", selection: $model.prefs.defaultPlayPreset) {
                ForEach(0..<5, id: \.self) { i in Text("Ctrl+F\(i + 1)").tag(i) }
            }
            ForEach(0..<5, id: \.self) { i in
                HStack {
                    Text("Ctrl+F\(i + 1)").frame(width: 70, alignment: .leading)
                    Picker("Inicio", selection: $model.prefs.playPresets[i].start) {
                        ForEach(posNames.filter { $0.0 != .fileTail }, id: \.0) { Text($0.1).tag($0.0) }
                    }.labelsHidden()
                    Text("→")
                    Picker("Fin", selection: $model.prefs.playPresets[i].end) {
                        ForEach(posNames.filter { $0.0 != .fileHead }, id: \.0) { Text($0.1).tag($0.0) }
                    }.labelsHidden()
                }
            }
        }
    }

    private var uttTiming: some View {
        Section("Utterance Timing Check Settings (F8)") {
            Stepper("Tempo: \(model.prefs.uttTempo) BPM", value: $model.prefs.uttTempo, in: 20...400)
            Stepper("Clicks before the voice: \(model.prefs.uttPreCount)", value: $model.prefs.uttPreCount, in: 0...20)
            HStack {
                Text("Mix (click ↔ voz)")
                Slider(value: $model.prefs.uttMix, in: 0...1, step: 0.1)
                Text(String(format: "%.1f", model.prefs.uttMix)).monospacedDigit()
            }
        }
    }

    // MARK: archivos

    private var files: some View {
        Section("Archivos y deshacer") {
            Toggle("Guardar oto.ini en Shift-JIS (UTAU clásico). Desactivado = UTF-8", isOn: $model.prefs.writeShiftJIS)
            Stepper("Límite de deshacer: \(model.prefs.undoLimitMB) MB", value: $model.prefs.undoLimitMB, in: 1...500)
            Stepper("Copia automática de seguridad cada \(model.prefs.autoBackupMinutes) min (0 = no)",
                    value: $model.prefs.autoBackupMinutes, in: 0...120)
        }
    }

    private var view: some View {
        Section("Vista") {
            Toggle("Mostrar el wav completo al cambiar de fila", isOn: $model.prefs.showWhole)
            Picker("Eje de tiempo", selection: $model.prefs.timeUnitBar) {
                Text("Second").tag(false)
                Text("Musical Bar").tag(true)
            }
            if model.prefs.timeUnitBar {
                Stepper("BPM: \(Int(model.prefs.bpm))", value: $model.prefs.bpm, in: 20...400)
            }
        }
    }

    private var audioSection: some View {
        Section("Audio y botones") {
            Toggle("Mezclar con la música de otras apps (no pausarla al reproducir)", isOn: $model.prefs.mixWithOthers)
            Stepper("Volumen de escucha: +\(Int(model.prefs.playbackGainDB)) dB", value: $model.prefs.playbackGainDB, in: 0...24, step: 1)
            NavigationLink("Orden de los botones de la barra") { ToolbarOrderView(model: model) }
        }
    }

    private var analysis: some View {
        Group {
            Section("Espectrograma / potencia / F0") {
                Toggle("Mostrar espectrograma", isOn: $model.prefs.showSpec)
                Toggle("Mostrar potencia", isOn: $model.prefs.showPow)
                Toggle("Mostrar F0", isOn: $model.prefs.showF0)
                Text("En iPad el F0 se calcula con un estimador propio (YIN) en lugar de ESPS; los valores pueden diferir un poco del original.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Section("Espectrograma") {
                Stepper("Frecuencia máxima: \(model.prefs.specTopFreq) Hz", value: $model.prefs.specTopFreq, in: 1000...24000, step: 500)
                Picker("Longitud FFT", selection: $model.prefs.specFFTLen) { ForEach([128, 256, 512, 1024, 2048], id: \.self) { Text("\($0)").tag($0) } }
                Picker("Longitud de ventana", selection: $model.prefs.specWinLen) { ForEach([32, 64, 128, 256, 512, 1024], id: \.self) { Text("\($0)").tag($0) } }
                Picker("Ventana", selection: $model.prefs.specWindow) { ForEach(["Hamming", "Hanning", "Bartlett", "Blackman", "Rectangle"], id: \.self) { Text($0).tag($0) } }
                Picker("Mapa de color", selection: $model.prefs.specColorMap) { Text("grey").tag("grey"); Text("color1").tag("color1"); Text("color2").tag("color2") }
                Stepper("Contraste: \(model.prefs.specContrast)", value: $model.prefs.specContrast, in: -100...100, step: 5)
                Stepper("Brillo: \(model.prefs.specBrightness)", value: $model.prefs.specBrightness, in: -100...100, step: 5)
            }
            Section("F0") {
                Stepper("F0 mínimo: \(Int(model.prefs.f0Min)) Hz", value: $model.prefs.f0Min, in: 30...400, step: 10)
                Stepper("F0 máximo: \(Int(model.prefs.f0Max)) Hz", value: $model.prefs.f0Max, in: 200...1500, step: 50)
                Stepper("Rango mostrado mín.: \(Int(model.prefs.f0ShowMin)) Hz", value: $model.prefs.f0ShowMin, in: 30...400, step: 10)
                Stepper("Rango mostrado máx.: \(Int(model.prefs.f0ShowMax)) Hz", value: $model.prefs.f0ShowMax, in: 100...1500, step: 50)
                Picker("Unidad", selection: $model.prefs.f0Unit) { Text("semitone").tag("semitone"); Text("Hz").tag("Hz") }
            }
        }
    }
}

struct ToolbarOrderView: View {
    @ObservedObject var model: BankModel
    private static let names: [String: String] = [
        "open": "Abrir", "recents": "Recientes", "save": "Guardar", "edit": "Edit (menú)", "tools": "Tools (menú)",
        "lock": "Solo Left Blank (candado)", "hide": "Ocultar tabla", "undo": "Deshacer", "redo": "Rehacer",
        "play": "Reproducir / Parar", "volume": "Volumen de escucha", "range": "Rango de reproducción", "f8": "F8 (timing)", "prev": "Fila anterior",
        "next": "Fila siguiente", "zoomOut": "Alejar", "zoomIn": "Acercar", "fit": "Ajustar al ancho", "settings": "Ajustes (engranaje)"
    ]

    var body: some View {
        List {
            ForEach(ToolbarLayout.resolve(model.prefs.toolbarOrder), id: \.self) { id in
                Text(Self.names[id] ?? id)
            }
            .onMove { from, to in
                var o = ToolbarLayout.resolve(model.prefs.toolbarOrder)
                o.move(fromOffsets: from, toOffset: to)
                model.prefs.toolbarOrder = o
            }
            Section {
                Button("Restaurar orden original", role: .destructive) { model.prefs.toolbarOrder = [] }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Orden de los botones")
    }
}
