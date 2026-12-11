import SwiftUI

public struct ParametricEQView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @Environment(\.dismiss) var dismiss

    @State private var selectedBandIndex: Int = 0
    @State private var isSaveAlertPresented: Bool = false
    @State private var newPresetName: String = ""

    private var bandsCount: Int {
        playerVM.eqState.bands.count
    }

    private var safeBandIndex: Int {
        guard bandsCount > 0 else { return 0 }
        return min(max(0, selectedBandIndex), bandsCount - 1)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    curveCard
                    presetsCard
                    if bandsCount > 0 {
                        bandSelectorRow
                        bandEditorCard
                    }
                    filterStatusCard
                }
                .padding()
            }
            .background(Color(white: 0.06).ignoresSafeArea())
            .navigationTitle("Parametric EQ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") {
                        HapticFeedback.tap()
                        playerVM.resetEQ()
                    }
                    .foregroundColor(.orange)
                }
            }
            .onAppear {
                playerVM.refreshEQ()
            }
            .alert("Save EQ Preset", isPresented: $isSaveAlertPresented) {
                TextField("Preset name", text: $newPresetName)
                Button("Save") {
                    playerVM.saveEQPreset(newPresetName)
                    newPresetName = ""
                }
                Button("Cancel", role: .cancel) {
                    newPresetName = ""
                }
            } message: {
                Text("Save current parametric bands and preamp to Navidrome.")
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    // MARK: - Header Card

    private var headerCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("mpv Server DSP")
                    .font(.headline)
                Text(playerVM.eqState.enabled ? "Active • \(playerVM.eqState.activePreset)" : "Bypassed (Bit-Perfect)")
                    .font(.caption)
                    .foregroundColor(playerVM.eqState.enabled ? .cyan : .secondary)
            }
            Spacer()
            if let err = playerVM.eqError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                    .help(err)
            }
            Toggle("", isOn: Binding(
                get: { playerVM.eqState.enabled },
                set: { newVal in
                    HapticFeedback.tap()
                    playerVM.eqState.enabled = newVal
                    playerVM.pushEQDebounced()
                }
            ))
            .labelsHidden()
            .tint(.cyan)
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .cornerRadius(14)
    }

    // MARK: - Frequency Response Curve + Preamp

    private var curveCard: some View {
        VStack(spacing: 12) {
            EQResponseCurveView(
                eqState: playerVM.eqState,
                selectedBandIndex: safeBandIndex
            )
            .frame(height: 160)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Preamp")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%+.1f dB", playerVM.eqState.preamp))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundColor(.cyan)
                }
                Slider(
                    value: Binding(
                        get: { playerVM.eqState.preamp },
                        set: { newVal in
                            playerVM.eqState.preamp = (newVal * 2).rounded() / 2
                            playerVM.eqState.activePreset = "Custom"
                            playerVM.pushEQDebounced()
                        }
                    ),
                    in: -18...12,
                    step: 0.5
                )
                .tint(.cyan)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .cornerRadius(14)
    }

    // MARK: - Presets

    private var presetsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Presets")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    newPresetName = ""
                    isSaveAlertPresented = true
                } label: {
                    Label("Save", systemImage: "plus.circle")
                        .font(.caption.weight(.semibold))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(playerVM.eqState.presets) { preset in
                        let isActive = playerVM.eqState.activePreset == preset.name
                        HStack(spacing: 4) {
                            Button {
                                HapticFeedback.tap()
                                playerVM.applyEQPreset(preset.name)
                            } label: {
                                Text(preset.name)
                                    .font(.caption.weight(.semibold))
                            }
                            if !preset.builtIn {
                                Button {
                                    playerVM.deleteEQPreset(preset.name)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .opacity(0.7)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(isActive ? Color.cyan.opacity(0.22) : Color.white.opacity(0.08))
                        .foregroundColor(isActive ? .cyan : .white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20)
                                .stroke(isActive ? Color.cyan : Color.clear, lineWidth: 1)
                        )
                        .cornerRadius(20)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .cornerRadius(14)
    }

    // MARK: - Band Selector

    private var bandSelectorRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(playerVM.eqState.bands.enumerated()), id: \.element.id) { idx, band in
                    let isSelected = idx == safeBandIndex
                    Button {
                        HapticFeedback.tap(intensity: 0.4)
                        selectedBandIndex = idx
                    } label: {
                        VStack(spacing: 2) {
                            Text("B\(idx + 1) • \(band.type.shortName)")
                                .font(.system(size: 10, weight: .bold))
                            Text(band.formattedFreq)
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            Text(String(format: "%+.1f dB", band.gain))
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundColor(band.enabled ? (abs(band.gain) >= 0.05 ? .cyan : .secondary) : .red)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(isSelected ? Color.cyan.opacity(0.22) : Color.white.opacity(0.07))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(isSelected ? Color.cyan : Color.clear, lineWidth: 1.2)
                        )
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Selected Band Editor

    private var bandEditorCard: some View {
        let idx = safeBandIndex
        let band = playerVM.eqState.bands[idx]

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Band \(idx + 1)")
                    .font(.headline)
                Spacer()
                Picker("Type", selection: Binding(
                    get: { band.type },
                    set: { newType in
                        playerVM.eqState.bands[idx].type = newType
                        playerVM.eqState.activePreset = "Custom"
                        playerVM.pushEQDebounced()
                    }
                )) {
                    ForEach(EQFilterType.allCases) { ft in
                        Text(ft.displayName).tag(ft)
                    }
                }
                .pickerStyle(.menu)

                Toggle("", isOn: Binding(
                    get: { band.enabled },
                    set: { newVal in
                        playerVM.eqState.bands[idx].enabled = newVal
                        playerVM.eqState.activePreset = "Custom"
                        playerVM.pushEQDebounced()
                    }
                ))
                .labelsHidden()
                .tint(.cyan)
            }

            // Frequency (Logarithmic 20 Hz - 20 kHz)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Frequency")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(band.formattedFreq)
                        .font(.caption.monospacedDigit().weight(.bold))
                }
                Slider(
                    value: Binding(
                        get: { log10(max(20.0, min(20000.0, band.freq))) },
                        set: { logVal in
                            let hz = pow(10.0, logVal)
                            playerVM.eqState.bands[idx].freq = hz.rounded()
                            playerVM.eqState.activePreset = "Custom"
                            playerVM.pushEQDebounced()
                        }
                    ),
                    in: log10(20.0)...log10(20000.0)
                )
                .tint(.cyan)
            }

            // Gain (-15 to +15 dB)
            if band.type != .lowpass && band.type != .highpass {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Gain")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%+.1f dB", band.gain))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundColor(abs(band.gain) >= 0.05 ? .cyan : .primary)
                    }
                    Slider(
                        value: Binding(
                            get: { band.gain },
                            set: { newVal in
                                playerVM.eqState.bands[idx].gain = (newVal * 2).rounded() / 2
                                playerVM.eqState.activePreset = "Custom"
                                playerVM.pushEQDebounced()
                            }
                        ),
                        in: -15...15,
                        step: 0.5
                    )
                    .tint(.cyan)
                }
            }

            // Q Factor (0.2 to 10.0)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Q Factor (Bandwidth)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%.2f", band.q))
                        .font(.caption.monospacedDigit().weight(.bold))
                }
                Slider(
                    value: Binding(
                        get: { band.q },
                        set: { newVal in
                            playerVM.eqState.bands[idx].q = (newVal * 20).rounded() / 20
                            playerVM.eqState.activePreset = "Custom"
                            playerVM.pushEQDebounced()
                        }
                    ),
                    in: 0.2...10.0,
                    step: 0.05
                )
                .tint(.cyan)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .cornerRadius(14)
    }

    // MARK: - Filter Status

    private var filterStatusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Active mpv lavfi Filter")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            Text(playerVM.eqState.filter.isEmpty ? "(bypassed — bit-perfect output)" : playerVM.eqState.filter)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.white.opacity(0.04))
        .cornerRadius(12)
    }
}

private struct EQResponseCurveView: View {
    let eqState: EQState
    let selectedBandIndex: Int

    private let minLog = log10(20.0)
    private let maxLog = log10(20000.0)

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let midY = h / 2.0

            // Background
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.04)))

            // Frequency grid lines
            let gridFreqs: [Double] = [50, 100, 200, 500, 1000, 2000, 5000, 10000]
            for f in gridFreqs {
                let x = xForFreq(f, width: w)
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: h))
                context.stroke(p, with: .color(.white.opacity(0.08)), lineWidth: 1)
            }

            // 0 dB center line
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: 0, y: midY))
            zeroLine.addLine(to: CGPoint(x: w, y: midY))
            context.stroke(zeroLine, with: .color(.white.opacity(0.18)), lineWidth: 1)

            // Combined magnitude curve
            var curve = Path()
            let steps = 120
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let freq = pow(10.0, minLog + t * (maxLog - minLog))
                let db = eqState.responseDB(at: freq)
                let x = CGFloat(t) * w
                let y = yForDB(db, height: h)
                if i == 0 {
                    curve.move(to: CGPoint(x: x, y: y))
                } else {
                    curve.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(
                curve,
                with: .color(eqState.enabled ? .cyan : .gray),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
            )

            // Band control dots
            for (idx, band) in eqState.bands.enumerated() where band.enabled {
                let x = xForFreq(band.freq, width: w)
                let y = yForDB(eqState.enabled ? band.gain + eqState.preamp : 0, height: h)
                let radius: CGFloat = (idx == selectedBandIndex) ? 6.0 : 4.0
                let dotRect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fill(
                    Path(ellipseIn: dotRect),
                    with: .color(idx == selectedBandIndex ? .white : .cyan.opacity(0.8))
                )
            }
        }
    }

    private func xForFreq(_ freq: Double, width: CGFloat) -> CGFloat {
        let clamped = max(20.0, min(20000.0, freq))
        let norm = (log10(clamped) - minLog) / (maxLog - minLog)
        return CGFloat(norm) * width
    }

    private func yForDB(_ db: Double, height: CGFloat) -> CGFloat {
        let clamped = max(-18.0, min(18.0, db))
        let norm = clamped / 18.0
        return (height / 2.0) - CGFloat(norm) * (height / 2.0 - 12.0)
    }
}
