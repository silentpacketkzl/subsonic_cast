import SwiftUI

public struct SignalPathSheet: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var networkMonitor: NetworkMonitorService
    @Environment(\.dismiss) var dismiss

    private var nodes: [SignalPathNode] {
        playerVM.buildSignalPathNodes()
    }

    private var overallTier: SignalQualityTier {
        if nodes.contains(where: { $0.tier == .enhanced }) {
            return .enhanced
        }
        if nodes.contains(where: { $0.tier == .high }) {
            return .high
        }
        return .lossless
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Overall Signal Quality Banner (Roon-style)
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(tierColor(overallTier).opacity(0.2))
                                .frame(width: 48, height: 48)
                            Image(systemName: overallTier == .lossless ? "sparkles" : "waveform.path.ecg")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(tierColor(overallTier))
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Signal Path: \(overallTier.rawValue)")
                                .font(.headline)
                            if let song = playerVM.displayedSong {
                                Text("\(song.title) — \(song.artist)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(14)

                    // Active Bit-Depth / Sample-Rate Details & Quality Selector (for Navidrome)
                    if let song = playerVM.displayedSong {
                        let specs = playerVM.localPlayer.liveAudioSpecs
                        let codec = (specs.codec ?? song.suffix ?? "AUDIO").uppercased()
                        let bd = specs.bitDepth ?? song.bitDepth
                        let sr = specs.sampleRateHz ?? song.samplingRate
                        let br = specs.bitRateKbps ?? song.bitRate

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Active Stream Details")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondary)

                            HStack(spacing: 10) {
                                specChip(title: "Codec", value: codec)
                                if let bd, bd > 0 {
                                    specChip(title: "Bit Depth", value: "\(bd)-bit")
                                }
                                if let sr, sr > 0 {
                                    specChip(title: "Sample Rate", value: String(format: "%.1f kHz", Double(sr) / 1000.0))
                                }
                                if let br, br > 0 {
                                    specChip(title: "Bitrate", value: "\(br) kbps")
                                }
                            }

                            if song.source == .navidrome && !playerVM.isPlayingFromOfflineCache {
                                Picker("Stream Quality", selection: networkMonitor.connectionType == .cellular ? $networkMonitor.cellularQuality : $networkMonitor.wifiQuality) {
                                    ForEach(AudioQualityPreset.allCases) { preset in
                                        Text(preset.shortLabel).tag(preset)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .padding(.top, 4)
                            }
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.05))
                        .cornerRadius(14)
                    }

                    // Signal Chain Pipeline Nodes
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                            HStack(alignment: .top, spacing: 14) {
                                VStack(spacing: 0) {
                                    ZStack {
                                        Circle()
                                            .fill(tierColor(node.tier).opacity(0.22))
                                            .frame(width: 38, height: 38)
                                        Image(systemName: node.iconName)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(tierColor(node.tier))
                                    }

                                    if index < nodes.count - 1 {
                                        Rectangle()
                                            .fill(tierColor(node.tier).opacity(0.4))
                                            .frame(width: 2, height: 34)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(node.stage)
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundColor(tierColor(node.tier))
                                        Text("• \(node.tier.rawValue)")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(.secondary)
                                    }

                                    Text(node.title)
                                        .font(.system(size: 16, weight: .semibold))

                                    Text(node.detail)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.bottom, index < nodes.count - 1 ? 18 : 4)

                                Spacer()
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(16)
                }
                .padding()
            }
            .navigationTitle("Signal Path")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func specChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08))
        .cornerRadius(8)
    }

    private func tierColor(_ tier: SignalQualityTier) -> Color {
        switch tier {
        case .lossless: return .cyan
        case .high: return .green
        case .enhanced: return .orange
        }
    }
}
