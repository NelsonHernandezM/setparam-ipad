import SwiftUI
import OtoCore

/// Tabla de parámetros (equivalente a la ventana de lista de SetParam). Toque = seleccionar celda,
/// doble toque = editar. Con "Extender" activo, cada toque amplía la selección rectangular.
struct ParamTableView: View {
    @ObservedObject var model: BankModel

    private let cols: [TableColumn] = [.wav, .S, .O, .P, .C, .E, .alias]
    private let rowH: CGFloat = 30

    private func width(_ c: TableColumn) -> CGFloat {
        switch c {
        case .wav: return 120
        case .alias: return 150
        default: return 84
        }
    }

    private func title(_ c: TableColumn) -> String {
        switch c {
        case .wav: return "File"
        case .S: return "Offset"
        case .O: return "Overlap"
        case .P: return "Preutt."
        case .C: return "Consonant"
        case .E: return "Cutoff"
        case .alias: return "Alias"
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(cols, id: \.rawValue) { c in
                        Text(title(c)).font(.caption.bold())
                            .frame(width: width(c), height: 24, alignment: .leading).padding(.horizontal, 4)
                            .background(Color(white: 0.9))
                    }
                }
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(model.infos) { info in
                                rowView(info.id).id(info.id)
                            }
                        }
                    }
                    .onChange(of: model.selected) { s in
                        if let s { withAnimation { proxy.scrollTo(s, anchor: .center) } }
                    }
                }
            }
        }
        .background(Color(white: 0.98))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.5)))
    }

    private func rowView(_ r: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(cols, id: \.rawValue) { c in cell(r, c) }
        }
        .frame(height: rowH)
        .background(r == model.selected ? Color.accentColor.opacity(0.12) : Color.clear)
    }

    @ViewBuilder
    private func cell(_ r: Int, _ c: TableColumn) -> some View {
        let pos = CellPos(row: r, col: c.rawValue)
        let inSel = model.selectionRect?.contains(pos) ?? false
        Group {
            if model.editingCell == pos {
                CellEditor(initial: model.cellText(r, c)) { model.setCellText(pos, $0) } onCancel: { model.editingCell = nil }
            } else {
                Text(model.cellText(r, c)).font(.callout).lineLimit(1)
                    .foregroundColor(!model.infos[r].wavExists && c == .wav ? .red : .primary)
            }
        }
        .frame(width: width(c), height: rowH, alignment: .leading)
        .padding(.horizontal, 4)
        .background(inSel ? Color.accentColor.opacity(0.35) : Color.clear)
        .overlay(Rectangle().stroke(Color.gray.opacity(0.2), lineWidth: 0.5))
        .contentShape(Rectangle())
        .gesture(
            TapGesture(count: 2).onEnded { if c != .wav { model.tapCell(r, c.rawValue); model.editingCell = pos } }
                .exclusively(before: TapGesture().onEnded { model.tapCell(r, c.rawValue) })
        )
    }
}

private struct CellEditor: View {
    @State var text: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void
    @FocusState private var focus: Bool

    init(initial: String, onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        _text = State(initialValue: initial)
        self.onCommit = onCommit; self.onCancel = onCancel
    }

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.roundedBorder)
            .font(.callout)
            .focused($focus)
            .onSubmit { onCommit(text) }
            .onAppear { focus = true }
            .onChange(of: focus) { f in if !f { onCommit(text) } }
    }
}

// MARK: - hojas

struct ChangeCellsView: View {
    @ObservedObject var model: BankModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode: CellChangeMode = .add
    @State private var value = ""
    @State private var restriction: CellRestriction = .none
    @State private var rvalue = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Change about Selected Cells") {
                    Picker("Operación", selection: $mode) {
                        Text("Addition").tag(CellChangeMode.add)
                        Text("Subtraction").tag(CellChangeMode.subtract)
                        Text("Set to").tag(CellChangeMode.set)
                        Text("Convert to Integer").tag(CellChangeMode.toInteger)
                    }
                    if mode != .toInteger {
                        TextField("Value", text: $value).keyboardType(.numbersAndPunctuation)
                    }
                }
                Section("Scope Restriction") {
                    Picker("Alcance", selection: $restriction) {
                        Text("Unrestricted").tag(CellRestriction.none)
                        Text("equal").tag(CellRestriction.equal)
                        Text("Greater than or Equal").tag(CellRestriction.atLeast)
                        Text("Less than or Equal").tag(CellRestriction.atMost)
                    }
                    if restriction != .none {
                        TextField("Restriction Value", text: $rvalue).keyboardType(.numbersAndPunctuation)
                    }
                }
                if let r = model.selectionRect {
                    Text("Selección: \(r.height) filas × \(r.width) columnas").font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Cambiar valores")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") {
                        func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }
                        model.changeCells(mode: mode, value: num(value), restriction: restriction,
                                          restrictionValue: restriction == .none ? nil : num(rvalue))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SearchView: View {
    @ObservedObject var model: BankModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Buscar", text: $model.searchKeyword).autocorrectionDisabled()
                Picker("Coincidencia", selection: $model.searchFull) {
                    Text("Parcial").tag(false)
                    Text("Completa").tag(true)
                }.pickerStyle(.segmented)
                HStack {
                    Button("Anterior") { model.find(forward: false) }
                    Spacer()
                    Button("Siguiente") { model.find(forward: true) }.buttonStyle(.borderedProminent)
                }
                if let m = model.searchMessage { Text(m).foregroundColor(.orange).font(.footnote) }
            }
            .navigationTitle("Buscar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } } }
        }
        .presentationDetents([.height(280)])
    }
}
