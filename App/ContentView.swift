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
            paramFields
            ParamTableView(model: model)
                .frame(minHeight: 150, maxHeight: 280)
            HStack {
                Text(model.status).font(.footnote).foregroundColor(.secondary).lineLimit(1)
                if model.loading { ProgressView().scaleEffect(0.7) }
                Spacer()
                if model.dirty { Text("● sin guardar").font(.footnote).foregroundColor(.orange) }
            }
        }
        .padding(10)
    }

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button { showImporter = true } label: { Label("Abrir", systemImage: "folder") }
                Menu {
                    ForEach(Array(BookmarkStore.recents().enumerated()), id: \.offset) { _, u in
                        Button(u.lastPathComponent) { model.openFolder(u, remember: false) }
                    }
                } label: { Label("Recientes", systemImage: "clock") }
                Button { model.save() } label: { Label("Guardar", systemImage: "square.and.arrow.down") }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!model.dirty)
                editMenu
                Divider().frame(height: 24)
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .keyboardShortcut("z", modifiers: .command).disabled(!model.canUndo)
                Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
                Divider().frame(height: 24)
                Button { model.togglePlay() } label: {
                    Label(model.isPlaying ? "Parar" : "Reproducir", systemImage: model.isPlaying ? "stop.fill" : "play.fill")
                }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(model.sound == nil)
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
                Button { model.playUttTiming() } label: { Label("F8", systemImage: "metronome") }
                    .disabled(model.sound == nil)
                Divider().frame(height: 24)
                Button { model.selectPrevious() } label: { Image(systemName: "chevron.up") }
                    .keyboardShortcut(.upArrow, modifiers: [])
                Button { model.selectNext() } label: { Image(systemName: "chevron.down") }
                    .keyboardShortcut(.downArrow, modifiers: [])
                Divider().frame(height: 24)
                Button { vp.zoom(by: 1 / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                    .keyboardShortcut("-", modifiers: .command)
                Button { vp.zoom(by: 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                    .keyboardShortcut("=", modifiers: .command)
                Button { vp.fit() } label: { Image(systemName: "arrow.left.and.right") }
                Divider().frame(height: 24)
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .buttonStyle(.bordered)
            .labelStyle(.titleAndIcon)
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
