import AppKit
import Observation
import SwiftUI

@Observable
final class CalibrationSession {
    enum Step { case prepare, peak, white, saturation, compare }

    let steps: [Step]
    let display: Display
    var step = Step.prepare
    var saturation: Double
    /// Slider positions are PQ signal values.
    var peak: Double
    var name: String
    var showsOriginal = false
    /// Where the slider starts when there is no earlier measurement.
    private let initialPeak: Double?
    /// Brightness before the calibration, or `nil` when macOS cannot control it.
    private(set) var originalBrightness: Double?
    var brightness: Double {
        didSet { DisplayBrightness.set(brightness, on: display) }
    }
    /// Text being typed into the peak field, kept apart so it is not reformatted mid-edit.
    private var peakDraft: String?

    init(display: Display, previous: Calibration?) {
        self.display = display
        name = previous?.name ?? "\(display.name) HDR"
        saturation = previous?.saturation ?? 0
        // Start well below the limit so the pattern is visible at first.
        initialPeak = previous == nil ? PQ.signal(nits: display.peakNits / 4) : nil
        peak = initialPeak ?? PQ.signal(nits: previous!.peakNits)
        let current = DisplayBrightness.current(display)
        originalBrightness = current
        brightness = current ?? 1
        steps = current == nil ? [.prepare, .peak, .saturation, .compare] : [.prepare, .peak, .white, .saturation, .compare]
    }

    func moved(to display: Display) -> CalibrationSession {
        let session = CalibrationSession(display: display, previous: nil)
        session.name = name
        session.saturation = saturation
        session.step = .peak
        session.peak = peak
        session.originalBrightness = originalBrightness
        return session
    }

    var peakSlider: Double {
        get { peak }
        set { peakDraft = nil; peak = newValue }
    }

    var peakText: String {
        get { peakDraft ?? String(Int(PQ.nits(signal: peak).rounded())) }
        set {
            guard newValue != peakText else { return }
            peakDraft = newValue
            guard let nits = Double(newValue.filter(\.isNumber)) else { return }
            peak = PQ.signal(nits: min(max(nits, 80), maximumNits))
        }
    }

    /// The display's own report is not a limit: many TVs show more, especially with dynamic tone mapping.
    var maximumNits: Double { max(display.peakNits, AppModel.unlockedNits) }
    /// macOS clips the pattern at the peak it currently works with.
    var isPatternClipped: Bool { display.peakNits < AppModel.unlockedNits - 1 }
    /// An untouched slider is not a measurement and would cap HDR far too low.
    var canContinue: Bool { step != .peak || peak != initialPeak }

    var result: Calibration {
        Calibration(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines), saturation: saturation,
            peakNits: PQ.nits(signal: peak).rounded(), date: .now
        )
    }

    var pattern: Pattern {
        switch step {
        case .prepare: .blank
        case .white: .scene(saturation: 0)
        case .saturation: .scene(saturation: saturation)
        // The real profile is active here, so the picture itself stays unchanged.
        case .compare: .scene(saturation: 0)
        case .peak: .peak(nits: PQ.nits(signal: peak))
        }
    }
}

final class CalibrationWindow: NSWindow {
    init(model: AppModel, session: CalibrationSession, screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .mainMenu + 1
        backgroundColor = .black
        contentView = NSHostingView(rootView: CalibrationView(model: model, session: session))
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }
}

struct CalibrationView: View {
    let model: AppModel
    @Bindable var session: CalibrationSession

    var body: some View {
        ZStack(alignment: .bottom) {
            PatternView(pattern: session.pattern, peakNits: session.display.peakNits)
            if case .scene = session.pattern { sceneLabels }
            if session.step == .white { samplePage }
            panel
                .font(.title3)
                .frame(width: 900)
                .padding(32)
                .background(.black.opacity(0.85), in: .rect(cornerRadius: 32))
                .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(.white.opacity(0.15)) }
                .padding(.bottom, 48)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onExitCommand { model.cancel(session) }
    }

    /// Stands in for an ordinary window and covers the SDR picture, using the same layout as the shader.
    private var samplePage: some View {
        GeometryReader { geometry in
            let gap = geometry.size.width * 0.01
            let width = (geometry.size.width - 3 * gap) / 2
            VStack(alignment: .leading, spacing: 24) {
                Text("An ordinary page").font(.system(size: 48, weight: .bold))
                Text("This is how bright websites, documents and app windows will be. White should stay comfortable even when you read for a while. If it dazzles you or makes you squint, turn it down.")
                    .font(.system(size: 28))
                    .lineSpacing(8)
                Spacer()
            }
            .foregroundStyle(.black)
            .padding(64)
            .frame(width: width, height: width * 9 / 16, alignment: .topLeading)
            .background(.white)
            .offset(x: gap, y: geometry.size.height * 0.1)
        }
    }

    private var sceneLabels: some View {
        VStack {
            HStack {
                Text(session.step == .white ? "Ordinary content" : "SDR").frame(maxWidth: .infinity)
                Text("HDR").frame(maxWidth: .infinity)
            }
            .font(.largeTitle.bold())
            .foregroundStyle(.secondary)
            .padding(.top, 48)
            Spacer()
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Step \(session.steps.firstIndex(of: session.step)! + 1) of \(session.steps.count)")
                    .font(.body).foregroundStyle(.secondary)
                Text(title).font(.largeTitle.bold())
                Text(instructions).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            controls
            ForEach(model.interference[session.display.id] ?? [], id: \.self) { InterferenceLabel(text: $0) }
            HStack {
                Button("Cancel", role: .cancel) { model.cancel(session) }
                Spacer()
                if session.step != .prepare { Button("Back") { move(-1) } }
                if session.step == .compare {
                    Button("Save Calibration") { model.save(session) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(session.result.name.isEmpty)
                } else {
                    Button("Continue") { move(1) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!session.canContinue)
                }
            }
            .controlSize(.extraLarge)
        }
    }

    @ViewBuilder private var controls: some View {
        switch session.step {
        case .prepare:
            EmptyView()
        case .white:
            HStack(spacing: 16) {
                Slider(value: $session.brightness, in: 0.05...1)
                Text(Int((session.brightness * 100).rounded()), format: .percent).monospacedDigit().frame(width: 80, alignment: .trailing)
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let headroom = session.display.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
                Text("HDR can currently be up to \(Double(headroom).formatted(.number.precision(.fractionLength(1))))× brighter than ordinary white.")
            }
        case .saturation:
            HStack(spacing: 16) {
                Slider(value: $session.saturation, in: SaturationProfile.range)
                Text(saturationPercent).monospacedDigit().frame(width: 80, alignment: .trailing)
            }
        case .peak:
            HStack(spacing: 16) {
                Slider(value: $session.peakSlider, in: PQ.signal(nits: 80)...PQ.signal(nits: session.maximumNits))
                TextField("Peak brightness", text: $session.peakText)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                Text("nits")
            }
            if session.isPatternClipped {
                HStack(alignment: .top) {
                    Text("The pattern is only valid up to \(Int(session.display.peakNits.rounded())) nits right now; above that it always blends in. Do you know the display’s real brightness? Just type it in. Otherwise unlock measuring up to \(Int(AppModel.unlockedNits)) nits.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Unlock Measuring…") { model.unlock(session) }
                }
            }
        case .compare:
            TextField("Calibration name", text: $session.name).textFieldStyle(.roundedBorder)
            if session.saturation > 0 {
                Picker("Colors", selection: $session.showsOriginal) {
                    Text("Before").tag(true)
                    Text("After").tag(false)
                }
                .pickerStyle(.segmented)
                .onChange(of: session.showsOriginal) { _, original in model.showOriginalProfile(original, session) }
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow { Text("Peak brightness"); Text("\(Int(session.result.peakNits)) nits") }
                GridRow { Text("Saturation"); Text(saturationPercent) }
            }
        }
    }

    private var title: LocalizedStringKey {
        switch session.step {
        case .prepare: "Preparing the display"
        case .white: "Ordinary content brightness"
        case .saturation: "Color saturation"
        case .peak: "Peak brightness"
        case .compare: "Review and save"
        }
    }

    private var instructions: LocalizedStringKey {
        switch session.step {
        case .prepare: "Leave the display in the mode you normally use and set up your usual room lighting. With dynamic tone mapping the pattern’s brightness can change with the content, so you can also type the peak brightness in as a number."
        case .white: "Set how bright the desktop, websites and documents should be. This is the same brightness you change with the keyboard. The brighter ordinary white is, the less HDR highlights stand out. It doesn’t change the peak brightness from the previous step."
        case .saturation: "The left end is the display’s original saturation. The range is small on purpose: with more saturation macOS would stop treating the display as HDR and Safari wouldn’t play HDR videos. For stronger colors, use the display’s own settings."
        case .peak: "Drag right until the squares in the middle just blend together. Don’t go any further."
        case .compare: "Check the result and give it a name. If the peak brightness changed, macOS asks for an administrator password and the screen goes black for a few seconds."
        }
    }

    private var saturationPercent: String {
        SaturationProfile.percent(session.saturation).formatted(.percent)
    }

    private func move(_ offset: Int) {
        let index = session.steps.firstIndex(of: session.step)! + offset
        guard session.steps.indices.contains(index) else { return }
        let next = session.steps[index]
        if session.step == .saturation, offset > 0 { model.applyProfile(session) }
        if session.showsOriginal { session.showsOriginal = false }
        // The saturation step simulates the profile, so the original has to be active there.
        if next == .saturation { model.showOriginalProfile(true, session) }
        session.peakSlider = session.peak
        session.step = next
    }
}
