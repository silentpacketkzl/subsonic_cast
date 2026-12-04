import Foundation
import Network
import Combine

@MainActor
public final class NetworkMonitorService: ObservableObject {
    public static let shared = NetworkMonitorService()

    @Published public private(set) var connectionType: NetworkConnectionType = .wifi
    @Published public private(set) var isConnected: Bool = true
    @Published public var wifiQuality: AudioQualityPreset {
        didSet {
            UserDefaults.standard.set(wifiQuality.rawValue, forKey: "quality_wifi")
            DiagnosticLogger.log(.network, "Wi-Fi quality set to \(wifiQuality.displayName)")
        }
    }
    @Published public var cellularQuality: AudioQualityPreset {
        didSet {
            UserDefaults.standard.set(cellularQuality.rawValue, forKey: "quality_cellular")
            DiagnosticLogger.log(.network, "Cellular quality set to \(cellularQuality.displayName)")
        }
    }

    public var activeQuality: AudioQualityPreset {
        switch connectionType {
        case .wifi, .other:
            return wifiQuality
        case .cellular:
            return cellularQuality
        }
    }

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.submusic.networkmonitor")

    private init() {
        let savedWifi = UserDefaults.standard.string(forKey: "quality_wifi") ?? AudioQualityPreset.original.rawValue
        let savedCell = UserDefaults.standard.string(forKey: "quality_cellular") ?? AudioQualityPreset.mp3_320.rawValue
        self.wifiQuality = AudioQualityPreset(rawValue: savedWifi) ?? .original
        self.cellularQuality = AudioQualityPreset(rawValue: savedCell) ?? .mp3_320

        monitor.pathUpdateHandler = { [weak self] path in
            let connected = (path.status == .satisfied)
            let type: NetworkConnectionType
            if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) {
                type = .wifi
            } else if path.usesInterfaceType(.cellular) {
                type = .cellular
            } else {
                type = .other
            }

            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let changed = (self.connectionType != type || self.isConnected != connected)
                self.isConnected = connected
                self.connectionType = type
                if changed {
                    DiagnosticLogger.log(.network, "Network changed -> \(type.rawValue) (connected=\(connected), quality=\(self.activeQuality.shortLabel))")
                }
            }
        }
        monitor.start(queue: queue)
    }
}
