import SwiftUI

@main
struct ExternityApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Externity", id: "main") { MainView(model: model) }
            .windowResizability(.contentSize)
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}

struct MainView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if model.displays.isEmpty {
                ContentUnavailableView("Žádný externí displej", systemImage: "display", description: Text("Připoj displej a zapni na něm HDR."))
            } else {
                Picker("Displej", selection: $model.selection) {
                    ForEach(model.displays) { Text($0.name).tag(Optional($0.id)) }
                }
                if let display = model.selected { details(display) }
            }
        }
        .padding(24)
        .frame(width: 520)
        .task { await model.watchInterference() }
        .disabled(model.busy != nil)
        .overlay {
            if let busy = model.busy {
                ProgressView(busy).padding(24).glassEffect(in: .rect(cornerRadius: 16))
            }
        }
        .alert("Externity", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }

    @ViewBuilder private func details(_ display: Display) -> some View {
        let calibration = model.records[display.id]?.calibration
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text("Maximální jas v macOS").foregroundStyle(.secondary)
                    Text(display.supportsHDR ? "\(Int(display.peakNits.rounded())) nitů" : "HDR je vypnuté")
                }
                if let calibration {
                    GridRow { Text("Kalibrace").foregroundStyle(.secondary); Text(calibration.name) }
                    GridRow {
                        Text("Uloženo").foregroundStyle(.secondary)
                        Text(calibration.date, format: .dateTime.day().month().year().hour().minute())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        ForEach(notices(display), id: \.self) { InterferenceLabel(text: $0) }
        if BetterDisplay.isRunning, model.interference[display.id]?.isEmpty == true {
            Label("BetterDisplay běží a do kalibrace nezasahuje.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        }
        HStack {
            if model.needsCleanup(display) {
                Button("Dokončit vrácení změn") { model.cleanUp(display) }
            } else if calibration != nil {
                Button("Vrátit vše zpět") { model.restore(display) }
            }
            Spacer()
            Button(calibration == nil ? "Kalibrovat" : "Kalibrovat znovu") { model.begin(display) }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!display.supportsHDR)
        }
        .controlSize(.large)
    }

    private func notices(_ display: Display) -> [String] {
        var notices: [String] = []
        if !display.supportsHDR {
            notices.append("Zapni HDR v Nastavení systému › Displeje.")
        }
        if model.needsCleanup(display) {
            notices.append("Minulá kalibrace se nedokončila a displej má dočasné nastavení.")
        }
        return notices + (model.interference[display.id] ?? [])
    }
}

struct InterferenceLabel: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .symbolRenderingMode(.multicolor)
            .fixedSize(horizontal: false, vertical: true)
    }
}
