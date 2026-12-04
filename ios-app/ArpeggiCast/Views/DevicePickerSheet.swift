import SwiftUI
import AVKit

public struct AirPlayRoutePicker: UIViewRepresentable {
    public func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = .systemPink
        picker.prioritizesVideoDevices = false
        return picker
    }

    public func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

public struct DevicePickerSheet: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @Environment(\.dismiss) var dismiss

    public var body: some View {
        NavigationStack {
            List {
                // Section 1: This iPhone + AirPlay
                Section(header: Text("Device Audio")) {
                    Button(action: {
                        playerVM.selectOutputMode(.local)
                        dismiss()
                    }) {
                        HStack(spacing: 14) {
                            Image(systemName: "iphone")
                                .font(.system(size: 22))
                                .foregroundColor(playerVM.outputMode == .local ? .pink : .primary)
                                .frame(width: 36, height: 36)
                                .background(playerVM.outputMode == .local ? Color.pink.opacity(0.18) : Color.gray.opacity(0.15))
                                .cornerRadius(8)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("This iPhone")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.primary)
                                Text(playerVM.outputMode == .local ? "Active output" : "Transfer playback to iPhone")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            if playerVM.outputMode == .local {
                                activeBadge(color: .pink)
                            }
                        }
                    }

                    HStack(spacing: 14) {
                        AirPlayRoutePicker()
                            .frame(width: 36, height: 36)
                            .background(Color.gray.opacity(0.15))
                            .cornerRadius(8)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("AirPlay & Bluetooth")
                                .font(.system(size: 15, weight: .medium))
                            Text("Tap icon to choose HomePod, Apple TV, or headphones")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // Section 2: Navidrome Server Jukebox (Yuzic-style)
                Section(
                    header: HStack {
                        Text("Navidrome Jukebox")
                        Spacer()
                        Button(action: {
                            playerVM.jukeboxService.refreshFullState()
                        }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                        }
                    },
                    footer: Text("Controls Navidrome's server-side audio output (MPV / DAC / Amp) directly via Subsonic jukeboxControl.")
                ) {
                    Button(action: {
                        playerVM.selectOutputMode(.jukebox)
                        dismiss()
                    }) {
                        HStack(spacing: 14) {
                            Image(systemName: "hifispeaker.2.fill")
                                .font(.system(size: 22))
                                .foregroundColor(playerVM.outputMode == .jukebox ? .green : .primary)
                                .frame(width: 36, height: 36)
                                .background(playerVM.outputMode == .jukebox ? Color.green.opacity(0.18) : Color.gray.opacity(0.15))
                                .cornerRadius(8)

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Navidrome Server Jukebox")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(playerVM.outputMode == .jukebox ? .green : .primary)

                                if let err = playerVM.jukeboxService.lastError {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                } else if let jbSong = playerVM.jukeboxService.currentSong {
                                    Text("\(playerVM.jukeboxService.isPlaying ? "Playing" : "Paused"): \(jbSong.title) • \(playerVM.jukeboxService.queue.count) queued")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                } else if playerVM.jukeboxService.isAvailable {
                                    Text("Ready • Server audio hardware output")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                } else {
                                    Text("Tap to connect & transfer playback")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }

                            Spacer()

                            if playerVM.outputMode == .jukebox {
                                activeBadge(color: .green)
                            }
                        }
                    }

                    if playerVM.jukeboxService.isAvailable && !playerVM.jukeboxService.queue.isEmpty {
                        HStack {
                            Button(action: {
                                playerVM.jukeboxService.togglePlayPause()
                            }) {
                                Label(
                                    playerVM.jukeboxService.isPlaying ? "Pause Jukebox" : "Resume Jukebox",
                                    systemImage: playerVM.jukeboxService.isPlaying ? "pause.fill" : "play.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(.green)

                            Spacer()

                            Button(action: {
                                playerVM.jukeboxService.next()
                            }) {
                                Label("Next", systemImage: "forward.fill")
                                    .font(.subheadline)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Section 3: PC Speaker WebSocket Cast
                let remoteCastDevices = playerVM.castService.devices.filter { $0.id != "local" }
                Section(
                    header: Text("PC Speakers (WebSocket Cast)"),
                    footer: Text("Streams to your Windows/Mac receiver running server.js on the local network.")
                ) {
                    if remoteCastDevices.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "wifi.slash")
                                .foregroundColor(.secondary)
                            Text("No PC Speaker receiver detected on relay")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        ForEach(remoteCastDevices) { device in
                            let isCurrent = playerVM.outputMode == .pcCast && playerVM.castService.activeDeviceId == device.id
                            Button(action: {
                                playerVM.selectOutputMode(.pcCast, castDevice: device)
                                dismiss()
                            }) {
                                HStack(spacing: 14) {
                                    Image(systemName: "desktopcomputer")
                                        .font(.system(size: 20))
                                        .foregroundColor(isCurrent ? .cyan : .primary)
                                        .frame(width: 36, height: 36)
                                        .background(isCurrent ? Color.cyan.opacity(0.18) : Color.gray.opacity(0.15))
                                        .cornerRadius(8)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.name)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(isCurrent ? .cyan : .primary)
                                        Text("WebSocket Speaker Relay")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }

                                    Spacer()

                                    if isCurrent {
                                        activeBadge(color: .cyan)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Audio Output")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func activeBadge(color: Color) -> some View {
        Text("ACTIVE")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.black)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color)
            .cornerRadius(8)
    }
}
