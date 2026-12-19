import SwiftUI
import OtoCore

enum ImportTarget { case merge, complement }

/// Change Aliases (doTransAlias): %m nombre, %s sufijo, %a alias, %f nombre de wav, %r nº de duplicado.
struct AliasToolView: View {
    @ObservedObject var model: BankModel
    @Environment(\.dismiss) private var dismiss
    @State private var rule = "%a"
    @State private var delPre = 0
    @State private var delPost = 0
    @State private var aliasMax = 0
    @State private var all = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Regla") {
                    TextField("Alias nuevo", text: $rule).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Text("%m nombre del sonido · %s sufijo · %a alias actual · %f nombre del wav · %r número si se repite")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Antes de aplicar %a, quitar letras") {
                    Stepper("Del principio: \(delPre)", value: $delPre, in: 0...20)
                    Stepper("Del final: \(delPost)", value: $delPost, in: 0...20)
                }
                Section("Duplicados (%r)") {
                    Stepper(aliasMax == 0 ? "Máximo: sin límite" : "Máximo: \(aliasMax) (las que sobren se borran)", value: $aliasMax, in: 0...99)
                }
                Section { Picker("Aplicar a", selection: $all) { Text("Todas las filas").tag(true); Text("Selección").tag(false) }.pickerStyle(.segmented) }
            }
            .navigationTitle("Change Aliases")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") {
                        model.transformAliases(rule: rule, delPre: delPre, delPost: delPost, aliasMax: aliasMax, all: all)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct TrimView: View {
    @ObservedObject var model: BankModel
    @Environment(\.dismiss) private var dismiss
    @State private var head = "0"
    @State private var tail = "0"

    var body: some View {
        NavigationStack {
            Form {
                Section("Quitar de cada wav (segundos)") {
                    TextField("Del inicio", text: $head).keyboardType(.decimalPad)
                    TextField("Del final", text: $tail).keyboardType(.decimalPad)
                }
                Section {
                    Text("Se sobrescriben los wavs de la carpeta. Antes se copian a setparam-backup/. Deshacer solo revierte los parámetros, no los wavs.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Trim wav files")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Recortar") {
                        model.trimAllWavs(head: Double(head.replacingOccurrences(of: ",", with: ".")) ?? 0,
                                          tail: Double(tail.replacingOccurrences(of: ",", with: ".")) ?? 0)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct UstView: View {
    @ObservedObject var model: BankModel
    @Environment(\.dismiss) private var dismiss
    @State private var limit = 0
    @State private var picking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(limit == 0 ? "Duplicados por letra: sin límite" : "Duplicados por letra: \(limit)", value: $limit, in: 0...20)
                    Text("Se borran del oto.ini las filas que el .ust no usa. Se puede deshacer; guarda con un backup como siempre.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section { Button("Elegir .ust y borrar las filas no usadas…") { picking = true } }
            }
            .navigationTitle("Pick up voices for a .ust")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.data, .plainText]) { result in
                if case .success(let url) = result {
                    model.pickUpFromUst(url: url, limit: limit, delete: true, comment: "")
                    dismiss()
                }
            }
        }
    }
}
