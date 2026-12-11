import Foundation

public enum EQFilterType: String, CaseIterable, Codable, Identifiable {
    case peaking
    case lowshelf
    case highshelf
    case lowpass
    case highpass

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .peaking: return "Peaking"
        case .lowshelf: return "Low Shelf"
        case .highshelf: return "High Shelf"
        case .lowpass: return "Low Pass"
        case .highpass: return "High Pass"
        }
    }

    public var shortName: String {
        switch self {
        case .peaking: return "PK"
        case .lowshelf: return "LS"
        case .highshelf: return "HS"
        case .lowpass: return "LP"
        case .highpass: return "HP"
        }
    }
}

public struct EQBand: Identifiable, Codable, Equatable {
    public var id: Int
    public var enabled: Bool
    public var type: EQFilterType
    public var freq: Double
    public var gain: Double
    public var q: Double

    public init(id: Int, enabled: Bool = true, type: EQFilterType = .peaking, freq: Double, gain: Double = 0, q: Double = 1.2) {
        self.id = id
        self.enabled = enabled
        self.type = type
        self.freq = freq
        self.gain = gain
        self.q = q
    }

    public var formattedFreq: String {
        if freq >= 1000 {
            let khz = freq / 1000.0
            return khz >= 10 ? String(format: "%.0f kHz", khz) : String(format: "%.1f kHz", khz)
        }
        return "\(Int(freq.rounded())) Hz"
    }
}

public struct EQPreset: Identifiable, Codable, Equatable {
    public var id: String { name }
    public var name: String
    public var builtIn: Bool
    public var preamp: Double
    public var bands: [EQBand]

    public init(name: String, builtIn: Bool, preamp: Double, bands: [EQBand]) {
        self.name = name
        self.builtIn = builtIn
        self.preamp = preamp
        self.bands = bands
    }
}

public struct EQState: Codable, Equatable {
    public var enabled: Bool
    public var preamp: Double
    public var activePreset: String
    public var filter: String
    public var bands: [EQBand]
    public var presets: [EQPreset]

    public init(
        enabled: Bool = false,
        preamp: Double = 0,
        activePreset: String = "Flat",
        filter: String = "",
        bands: [EQBand] = EQState.defaultBands,
        presets: [EQPreset] = []
    ) {
        self.enabled = enabled
        self.preamp = preamp
        self.activePreset = activePreset
        self.filter = filter
        self.bands = bands
        self.presets = presets
    }

    public static let defaultBands: [EQBand] = [
        EQBand(id: 1, enabled: true, type: .lowshelf, freq: 80, gain: 0, q: 0.71),
        EQBand(id: 2, enabled: true, type: .peaking, freq: 250, gain: 0, q: 1.2),
        EQBand(id: 3, enabled: true, type: .peaking, freq: 1000, gain: 0, q: 1.2),
        EQBand(id: 4, enabled: true, type: .peaking, freq: 3500, gain: 0, q: 1.4),
        EQBand(id: 5, enabled: true, type: .peaking, freq: 8000, gain: 0, q: 1.4),
        EQBand(id: 6, enabled: true, type: .highshelf, freq: 12000, gain: 0, q: 0.71)
    ]

    /// Computes approximate combined magnitude response in dB at frequency `f` (Hz) for plotting.
    public func responseDB(at freq: Double, sampleRate: Double = 48000) -> Double {
        guard enabled else { return 0 }
        var totalDB = preamp
        for band in bands where band.enabled {
            totalDB += biquadMagnitudeDB(band: band, freq: freq, sampleRate: sampleRate)
        }
        return totalDB
    }

    private func biquadMagnitudeDB(band: EQBand, freq: Double, sampleRate: Double) -> Double {
        let f0 = max(20.0, min(sampleRate * 0.49, band.freq))
        let q = max(0.1, band.q)
        let w0 = 2.0 * Double.pi * f0 / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * q)
        let a = pow(10.0, band.gain / 40.0)

        var b0 = 1.0, b1 = 0.0, b2 = 0.0
        var a0 = 1.0, a1 = 0.0, a2 = 0.0

        switch band.type {
        case .peaking:
            b0 = 1.0 + alpha * a
            b1 = -2.0 * cosW0
            b2 = 1.0 - alpha * a
            a0 = 1.0 + alpha / a
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha / a
        case .lowshelf:
            let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha
            b0 = a * ((a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha)
            b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW0)
            b2 = a * ((a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha)
            a0 = (a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha
            a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW0)
            a2 = (a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha
        case .highshelf:
            let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha
            b0 = a * ((a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha)
            b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW0)
            b2 = a * ((a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha)
            a0 = (a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha
            a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosW0)
            a2 = (a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha
        case .lowpass:
            b0 = (1.0 - cosW0) / 2.0
            b1 = 1.0 - cosW0
            b2 = (1.0 - cosW0) / 2.0
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha
        case .highpass:
            b0 = (1.0 + cosW0) / 2.0
            b1 = -(1.0 + cosW0)
            b2 = (1.0 + cosW0) / 2.0
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha
        }

        let w = 2.0 * Double.pi * freq / sampleRate
        let cw = cos(w)
        let sw = sin(w)
        let c2w = cos(2.0 * w)
        let s2w = sin(2.0 * w)

        let numRe = b0 + b1 * cw + b2 * c2w
        let numIm = -(b1 * sw + b2 * s2w)
        let denRe = a0 + a1 * cw + a2 * c2w
        let denIm = -(a1 * sw + a2 * s2w)

        let mag2 = (numRe * numRe + numIm * numIm) / max(1e-12, denRe * denRe + denIm * denIm)
        return 10.0 * log10(max(1e-8, mag2))
    }
}
