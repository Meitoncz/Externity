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
                Text("Běžná stránka").font(.system(size: 48, weight: .bold))
                Text("Takhle jasně budou svítit weby, dokumenty a okna aplikací. Bílá má být příjemná i po delším čtení. Jestli tě oslňuje nebo musíš přivírat oči, uber.")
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
                Text(session.step == .white ? "Běžný obsah" : "SDR").frame(maxWidth: .infinity)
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
                Text("Krok \(session.steps.firstIndex(of: session.step)! + 1) z \(session.steps.count)")
                    .font(.body).foregroundStyle(.secondary)
                Text(title).font(.largeTitle.bold())
                Text(instructions).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            controls
            ForEach(model.interference[session.display.id] ?? [], id: \.self) { InterferenceLabel(text: $0) }
            HStack {
                Button("Zrušit", role: .cancel) { model.cancel(session) }
                Spacer()
                if session.step != .prepare { Button("Zpět") { move(-1) } }
                if session.step == .compare {
                    Button("Uložit kalibraci") { model.save(session) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(session.result.name.isEmpty)
                } else {
                    Button("Pokračovat") { move(1) }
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
                Text("\(Int((session.brightness * 100).rounded())) %").monospacedDigit().frame(width: 80, alignment: .trailing)
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let headroom = session.display.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
                Text("HDR teď může být až \(Double(headroom).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "cs"))))× jasnější než běžná bílá.")
            }
        case .saturation:
            HStack(spacing: 16) {
                Slider(value: $session.saturation, in: SaturationProfile.range)
                Text(saturationPercent).monospacedDigit().frame(width: 80, alignment: .trailing)
            }
        case .peak:
            HStack(spacing: 16) {
                Slider(value: $session.peakSlider, in: PQ.signal(nits: 80)...PQ.signal(nits: session.maximumNits))
                TextField("Maximální jas", text: $session.peakText)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                Text("nitů")
            }
            if session.isPatternClipped {
                HStack(alignment: .top) {
                    Text("Vzor teď platí jen do \(Int(session.display.peakNits.rounded())) nitů, výš splyne vždycky. Znáš skutečný jas displeje? Napiš ho rovnou. Jinak si odemkni měření až do \(Int(AppModel.unlockedNits)) nitů.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Odemknout měření…") { model.unlock(session) }
                }
            }
        case .compare:
            TextField("Název kalibrace", text: $session.name).textFieldStyle(.roundedBorder)
            if session.saturation > 0 {
                Picker("Barvy", selection: $session.showsOriginal) {
                    Text("Před").tag(true)
                    Text("Po").tag(false)
                }
                .pickerStyle(.segmented)
                .onChange(of: session.showsOriginal) { _, original in model.showOriginalProfile(original, session) }
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow { Text("Maximální jas"); Text("\(Int(session.result.peakNits)) nitů") }
                GridRow { Text("Sytost"); Text(saturationPercent) }
            }
        }
    }

    private var title: String {
        switch session.step {
        case .prepare: "Příprava displeje"
        case .white: "Jas běžného obsahu"
        case .saturation: "Sytost barev"
        case .peak: "Maximální jas"
        case .compare: "Kontrola a uložení"
        }
    }

    private var instructions: String {
        switch session.step {
        case .prepare: "Nech displej v režimu, který normálně používáš, a nastav obvyklé osvětlení místnosti. S dynamickým mapováním tónů se jas vzoru může měnit podle obsahu, proto můžeš maximální jas zadat i číslem."
        case .white: "Nastav, jak jasně má svítit plocha, weby a dokumenty. Je to stejný jas, jaký měníš klávesami. Čím jasnější je běžná bílá, tím méně vyniknou světla v HDR. Maximální jas z minulého kroku se tím nemění."
        case .saturation: "0 % je původní sytost displeje. Rozsah je schválně malý: s vyšší sytostí by macOS přestal displej považovat za HDR a Safari by nepřehrávalo HDR videa. Výraznější sytost nastav přímo na displeji."
        case .peak: "Posouvej doprava, dokud čtverce uprostřed právě nesplynou. Dál už nechoď."
        case .compare: "Zkontroluj výsledek a pojmenuj ho. Když se změnil maximální jas, macOS si řekne o heslo správce a obrazovka na pár sekund zčerná."
        }
    }

    private var saturationPercent: String {
        "\(Int((session.saturation / SaturationProfile.range.upperBound * 100).rounded())) %"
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
