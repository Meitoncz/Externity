import SwiftUI

@main
struct ExternityApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Externity", id: "main") { MainView(model: model) }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
            .windowBackgroundDragBehavior(.enabled)
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}

/// Colors taken from the app icon.
private enum Palette {
    static let plum = Color(red: 0.13, green: 0.06, blue: 0.13)
    static let wine = Color(red: 0.39, green: 0.13, blue: 0.27)
    static let coral = Color(red: 0.91, green: 0.36, blue: 0.38)
    static let apricot = Color(red: 0.98, green: 0.73, blue: 0.50)
}

struct MainView: View {
    @Bindable var model: AppModel
    @State private var isRenaming = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 20) {
            header
            if model.displays.isEmpty {
                ContentUnavailableView("No external display", systemImage: "display", description: Text("Connect a display and turn on HDR for it."))
                    .padding(.vertical, 24)
                    .glassEffect(in: .rect(cornerRadius: 24))
            } else if let display = model.selected {
                details(display)
            }
        }
        .padding([.horizontal, .bottom], 28)
        .padding(.top, 8)
        .frame(width: 600)
        .containerBackground(for: .window) { Backdrop() }
        .preferredColorScheme(.dark)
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

    private var header: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .shadow(color: Palette.coral.opacity(0.45), radius: 32)
                .accessibilityHidden(true)
            Text("Externity")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(.linearGradient(colors: [.white, Palette.apricot], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("HDR calibration for external displays").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func details(_ display: Display) -> some View {
        let calibration = model.records[display.id]?.calibration
        let needsCleanup = model.needsCleanup(display)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(display.name, systemImage: "display").font(.headline)
                Spacer()
                if model.displays.count > 1 {
                    Picker("Display", selection: $model.selection) {
                        ForEach(model.displays) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if display.supportsHDR {
                    Text(Int(display.peakNits.rounded()), format: .number)
                        .font(.system(size: 52, weight: .semibold, design: .rounded))
                        .contentTransition(.numericText())
                    Text("nits").font(.title2).foregroundStyle(.secondary)
                } else {
                    Text("HDR is off").font(.title.weight(.semibold))
                }
                Spacer()
                Text("Peak brightness in macOS").foregroundStyle(.secondary)
            }
            if let calibration {
                Divider()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(calibration.name).font(.title3.weight(.semibold)).lineLimit(1)
                        Text("Saturation \(SaturationProfile.percent(calibration.saturation).formatted(.percent)) · saved \(calibration.date.formatted(.dateTime.day().month().year().hour().minute()))")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Rename", systemImage: "pencil") {
                        newName = calibration.name
                        isRenaming = true
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Rename Calibration")
                    .disabled(needsCleanup)
                }
            }
        }
        .padding(20)
        .glassEffect(in: .rect(cornerRadius: 24))
        .alert("Rename Calibration", isPresented: $isRenaming) {
            TextField("Calibration name", text: $newName)
            Button("Rename") { model.rename(display, to: newName) }
            Button("Cancel", role: .cancel) {}
        }

        status(display)

        HStack(spacing: 12) {
            Button("Import…") { model.importCalibration(display) }
                .disabled(!display.supportsHDR || needsCleanup)
            if calibration != nil {
                Button("Export…") { model.exportCalibration(display) }
            }
            if needsCleanup {
                Button("Finish Restoring") { model.cleanUp(display) }
            } else if calibration != nil {
                Button("Restore Original") { model.restore(display) }
            }
            Spacer()
            Button(calibration == nil ? "Calibrate" : "Calibrate Again") { model.begin(display) }
                .buttonStyle(.glassProminent)
                .tint(Palette.coral)
                .keyboardShortcut(.defaultAction)
                .disabled(!display.supportsHDR)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }

    @ViewBuilder private func status(_ display: Display) -> some View {
        let notices = notices(display)
        let isClear = BetterDisplay.isRunning && model.interference[display.id]?.isEmpty == true
        if !notices.isEmpty || isClear {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(notices, id: \.self) { InterferenceLabel(text: $0) }
                if isClear {
                    Label("BetterDisplay is running and doesn’t affect the calibration.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
        }
    }

    private func notices(_ display: Display) -> [String] {
        var notices: [String] = []
        if !display.supportsHDR {
            notices.append(String(localized: "Turn on HDR in System Settings › Displays."))
        }
        if model.needsCleanup(display) {
            notices.append(String(localized: "The last calibration wasn’t finished and the display still has temporary settings."))
        }
        return notices + (model.interference[display.id] ?? [])
    }
}

/// Soft light in the icon's colors, which also gives the glass something to refract.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.wine, Palette.plum], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Palette.coral.opacity(0.55), .clear], center: UnitPoint(x: 0.12, y: 0.42), startRadius: 0, endRadius: 300)
            RadialGradient(colors: [Palette.apricot.opacity(0.4), .clear], center: UnitPoint(x: 0.92, y: 0.62), startRadius: 0, endRadius: 280)
        }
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
