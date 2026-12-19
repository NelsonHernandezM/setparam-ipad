import SwiftUI
import UniformTypeIdentifiers
import OtoCore

struct ContentView: View {
    @StateObject private var model = BankModel()
    @StateObject private var vp = Viewport()
    @State private var showImporter = false
    @State private var showSettings = false
    @State private var showChange = false
    @State private var showSearch = false
    @State private var showAliasTool = false
    @State private var showTrim = false
    @State private var showVolume = false
    @State private var showUst = false
    @State private var importTarget: ImportTarget? = nil
    @State private var confirmCut = false
    @State private var search = ""
    @State private var visibility = NavigationSplitViewVisibility.all

    private var filtered: [EntryInfo] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return model.infos }
        return model.infos.filter { $0.alias.lowercased().contains(q) || $0.wav.lowercased().contains(q) }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            sidebar
                .navigationTitle(model.folderName.isEmpty ? "SetParam Pad" : model.folderName)
        } detail: {
            editor
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) { currentName }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.openFolder(url) }
        }
        .alert("Recuperar cambios", isPresented: Binding(get: { model.pendingDraft != nil }, set: { _ in })) {
            Button("Recuperar") { model.restoreDraft() }
            Button("Descartar", role: .destructive) { model.discardDraft() }
        } message: { Text(model.pendingDraft ?? "") }
        .sheet(isPresented: $showSettings) { SettingsView(model: model) }
        .sheet(isPresented: $showChange) { ChangeCellsView(model: model) }
        .sheet(isPresented: $showSearch) { SearchView(model: model) }
        .sheet(isPresented: $showAliasTool) { AliasToolView(model: model) }
        .sheet(isPresented: $showTrim) { TrimView(model: model) }
        .sheet(isPresented: $showUst) { UstView(model: model) }
        .fileImporter(isPresented: Binding(get: { importTarget != nil }, set: { if !$0 { importTarget = nil } }),
                      allowedContentTypes: [.data, .plainText]) { result in
            if case .success(let url) = result, let t = importTarget {
                switch t {
                case .merge: model.mergeOto(from: url)
                case .complement: model.complementAliases(from: url)
                }
            }
            importTarget = nil
        }
        .confirmationDialog("F9 recorta el archivo wav a S..E y lo sobrescribe (queda copia en setparam-backup/).",
                            isPresented: $confirmCut, titleVisibility: .visible) {
            Button("Recortar wav", role: .destructive) { model.cutBlank() }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Adjust Existing Right Blank", isPresented: Binding(
            get: { model.pendingENotation != nil }, set: { if !$0 { model.cancelENotation() } }), titleVisibility: .visible) {
            Button("Convert keeping the position in the wav") { model.applyENotation(preservePosition: true) }
            Button("Only change the sign") { model.applyENotation(preservePosition: false) }
            Button("Cancel", role: .cancel) { model.cancelENotation() }
        } message: {
            Text("Some right blank values use the other notation. Convert them?")
        }
        .onAppear { model.reopenLast() }
    }

    // MARK: lista de entradas

    private var sidebar: some View {
        List(selection: Binding<Int?>(get: { model.selected }, set: { if let v = $0 { model.select(v) } })) {
            ForEach(filtered) { info in
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.alias.isEmpty ? info.wav : info.alias).font(.body)
                    Text(info.wav).font(.caption2).foregroundColor(info.wavExists ? .secondary : .red)
                }
                .tag(info.id)
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $search, placement: .sidebar, prompt: "Buscar alias o wav")
        .overlay {
            if model.infos.isEmpty {
                Text("Abre una carpeta con oto.ini").foregroundColor(.secondary)
            }
        }
    }

    // MARK: editor

    private var editor: some View {
        VStack(spacing: 8) {
            toolbar
            WaveformView(model: model, vp: vp)
                .frame(minHeight: 220)
            AnalysisPanels(model: model, vp: vp)
            if !model.prefs.hideBottom {
                paramFields
                ParamTableView(model: model)
                    .frame(minHeight: 150, maxHeight: 280)
            }
            HStack {
                Text(model.status).font(.footnote).foregroundColor(.secondary).lineLimit(1)
                if model.loading { ProgressView().scaleEffect(0.7) }
                Spacer()
                if model.dirty { Text("● sin guardar").font(.footnote).foregroundColor(.orange) }
            }
        }
        .padding(10)
    }

    /// Wav y alias de la fila en edición, junto al botón de la lista.
    @ViewBuilder private var currentName: some View {
        if let s = model.selected, model.infos.indices.contains(s) {
            let i = model.infos[s]
            HStack(spacing: 8) {
                Text(i.alias.isEmpty ? i.wav : i.alias).font(.headline).lineLimit(1)
                if !i.alias.isEmpty { Text(i.wav).font(.subheadline).foregroundColor(.secondary).lineLimit(1) }
                Text("\(s + 1)/\(model.infos.count)").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ToolbarLayout.resolve(model.prefs.toolbarOrder), id: \.self) { id in
                    toolbarItem(id)
                }
            }
            .buttonStyle(.bordered)
            .labelStyle(.titleAndIcon)
        }
    }

    @ViewBuilder private func toolbarItem(_ id: String) -> some View {
        switch id {
        case "open":
            Button { showImporter = true } label: { Label("Abrir", systemImage: "folder") }
        case "recents":
            Menu {
                ForEach(Array(BookmarkStore.recents().enumerated()), id: \.offset) { _, u in
                    Button(u.lastPathComponent) { model.openFolder(u, remember: false) }
                }
            } label: { Label("Recientes", systemImage: "clock") }
        case "save":
            Button { model.save() } label: { Label("Guardar", systemImage: "square.and.arrow.down") }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!model.dirty)
        case "edit": editMenu
        case "tools": toolsMenu
        case "lock":
            Toggle(isOn: $model.prefs.lockOthers) { Label("Solo Left Blank", systemImage: model.prefs.lockOthers ? "lock.fill" : "lock.open") }
                .toggleStyle(.button)
        case "hide":
            Toggle(isOn: $model.prefs.hideBottom) { Label("Ocultar tabla", systemImage: "rectangle.bottomthird.inset.filled") }
                .toggleStyle(.button)
        case "undo":
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z", modifiers: .command).disabled(!model.canUndo)
        case "redo":
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
        case "play":
            Button { model.togglePlay() } label: {
                Label(model.isPlaying ? "Parar" : "Reproducir", systemImage: model.isPlaying ? "stop.fill" : "play.fill")
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(model.sound == nil)
        case "volume":
            Button { showVolume = true } label: {
                Label(model.prefs.playbackGainDB > 0 ? "+\(Int(model.prefs.playbackGainDB)) dB" : "Volumen", systemImage: "speaker.wave.2")
            }
            .popover(isPresented: $showVolume) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Volumen de escucha: +\(Int(model.prefs.playbackGainDB)) dB").font(.headline)
                    Slider(value: $model.prefs.playbackGainDB, in: 0...24, step: 1)
                    Text("Solo sube lo que oyes; no modifica los wavs ni el análisis. Aplica a la siguiente reproducción.")
                        .font(.footnote).foregroundColor(.secondary)
                    Button("0 dB") { model.prefs.playbackGainDB = 0 }
                }
                .padding().frame(width: 320)
            }
        case "range":
            Menu {
                ForEach(0..<model.presets.count, id: \.self) { i in
                    Button("Ctrl+F\(i + 1): \(presetName(model.presets[i]))\(i == model.defaultPreset ? "  ✓ predeterminado" : "")") {
                        model.play(preset: i)
                    }
                }
                Divider()
                Button("Archivo completo") { model.playWhole() }
            } label: { Label("Rango", systemImage: "waveform.path") }
                .disabled(model.sound == nil)
        case "f8":
            Button { model.playUttTiming() } label: { Label("F8", systemImage: "metronome") }
                .disabled(model.sound == nil)
        case "prev":
            Button { model.selectPrevious() } label: { Image(systemName: "chevron.up") }
                .keyboardShortcut(.upArrow, modifiers: [])
        case "next":
            Button { model.selectNext() } label: { Image(systemName: "chevron.down") }
                .keyboardShortcut(.downArrow, modifiers: [])
        case "zoomOut":
            Button { vp.zoom(by: 1 / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                .keyboardShortcut("-", modifiers: .command)
        case "zoomIn":
            Button { vp.zoom(by: 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                .keyboardShortcut("=", modifiers: .command)
        case "fit":
            Button { vp.fit() } label: { Image(systemName: "arrow.left.and.right") }
        case "settings":
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
        default: EmptyView()
        }
    }

    private var toolsMenu: some View {
        Menu {
            Button("Adjust to zero-cross (fila / selección)") { model.zeroCross(all: false) }
            Button("Adjust to zero-cross (todas)") { model.zeroCross(all: true) }
            Divider()
            Button("Change Aliases…") { showAliasTool = true }
            Button("Sort by KANA / vowel order") { model.sortByVowel() }
            Button("Sort by FID") { model.sortByFID() }
            Button("Complement VCV aliases") { model.complementAliases() }
            Button("Complement VCV aliases (otro oto.ini)…") { importTarget = .complement }
            Button("Complement を / ぢ / づ") { model.complementWo() }
            Divider()
            Button("Merge another oto.ini…") { importTarget = .merge }
            Button("Pick up voices for a .ust…") { showUst = true }
            Divider()
            Button("Cut blank (F9)…") { confirmCut = true }
            Button("Trim wav files…") { showTrim = true }
            Button("Convert all wavs to mono") { model.convertMonoAll() }
            Button("Remove DC from all wavs") { model.removeDCAll() }
            Button("Add \"_\" to wav names") { model.addUnderscore(whole: false) }
            Button("Add \"_\" to wav names and related files") { model.addUnderscore(whole: true) }
        } label: {
            Label("Tools", systemImage: "wrench.and.screwdriver")
        }
    }

    private var editMenu: some View {
        Menu {
            Button("Copy") { model.copySelection() }.keyboardShortcut("c", modifiers: .command)
            Button("Paste") { model.pasteSelection() }.keyboardShortcut("v", modifiers: .command)
            Button("Change The Values in the Selection…") { showChange = true }.keyboardShortcut("m", modifiers: .command)
            Divider()
            Button("Duplicate Parameter Row") { model.duplicateRow() }.keyboardShortcut("i", modifiers: .command)
            Button("Delete Parameter Row") { model.deleteRow() }.keyboardShortcut("d", modifiers: .command)
            Divider()
            Button("Find…") { showSearch = true }.keyboardShortcut("f", modifiers: .command)
            Button("Find Again") { model.find(forward: true) }.keyboardShortcut("g", modifiers: .command)
            Button("Find Previous") { model.find(forward: false) }.keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Toggle("Extender selección de celdas", isOn: $model.extendSelection)
            Toggle("Mover también las filas del mismo wav (Alt+F1 / Alt+F3)", isOn: $model.propagateSameWav)
            Divider()
            Button("Siguiente wav") { model.selectNextWav() }.keyboardShortcut(.downArrow, modifiers: .option)
            Button("Wav anterior") { model.selectPreviousWav() }.keyboardShortcut(.upArrow, modifiers: .option)
        } label: { Label("Editar", systemImage: "pencil.and.list.clipboard") }
    }

    private func presetName(_ p: PlayPreset) -> String {
        func n(_ x: PlayPos) -> String {
            switch x {
            case .fileHead: return "inicio"; case .S: return "Left Blank"; case .O: return "Overlap"
            case .P: return "Preutterance"; case .C: return "Consonant"; case .E: return "Right Blank"
            case .fileTail: return "final"
            }
        }
        return "\(n(p.start)) → \(n(p.end))"
    }

    private var paramFields: some View {
        HStack(spacing: 10) {
            ForEach([ParamKind.S, .C, .E, .P, .O], id: \.rawValue) { k in
                ParamField(kind: k, model: model)
                    .disabled(model.prefs.lockOthers && k != .S)
            }
        }
        .disabled(model.row == nil)
    }
}

struct ParamField: View {
    let kind: ParamKind
    @ObservedObject var model: BankModel
    @State private var text = ""
    @FocusState private var focused: Bool

    private var title: String {
        switch kind {
        case .S: return "Offset"; case .C: return "Consonant"; case .E: return "Cutoff"
        case .P: return "Preutterance"; case .O: return "Overlap"
        }
    }

    private var current: Double? { model.row?.u[kind] }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            HStack(spacing: 4) {
                TextField("0", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numbersAndPunctuation)
                    .focused($focused)
                    .onSubmit(commit)
                Button { nudge(-1) } label: { Image(systemName: "minus") }.buttonStyle(.bordered)
                Button { nudge(1) } label: { Image(systemName: "plus") }.buttonStyle(.bordered)
            }
        }
        .onAppear { refresh() }
        .onChange(of: current) { _ in if !focused { refresh() } }
        .onChange(of: focused) { f in if !f { commit() } }
    }

    private func refresh() { text = current.map { OtoFile.formatNumber($0) } ?? "" }

    private func commit() {
        let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let v = Double(t), let c = current, v != c { model.setValue(kind, ms: v) }
        refresh()
    }

    private func nudge(_ d: Double) {
        if let c = current { model.setValue(kind, ms: c + d) }
    }
}
