import AVFoundation
import Combine

enum EQPreset: String, CaseIterable, Identifiable, Codable {
    case flat, bassBoost, pop, rock, vocal

    var id: String { rawValue }

    var name: String {
        switch self {
        case .flat: return "Flat"
        case .bassBoost: return "Bass Boost"
        case .pop: return "Pop"
        case .rock: return "Rock"
        case .vocal: return "Vocal"
        }
    }

    /// Gains in dB for 60, 150, 400, 1k, 2.4k, 6k, 15k Hz.
    var gains: [Float] {
        switch self {
        case .flat:      return [0, 0, 0, 0, 0, 0, 0]
        case .bassBoost: return [7, 5.5, 3, 0, -0.5, 0, 0.5]
        case .pop:       return [-1, 1.5, 3.5, 4, 2.5, 0, -1]
        case .rock:      return [5, 3, -1.5, -2, 1, 3.5, 5]
        case .vocal:     return [-2.5, -1.5, 1.5, 4, 4.5, 2.5, 0]
        }
    }
}

/// Real-time 7-band equalizer driven by AVAudioUnitEQ inside the AVAudioEngine graph.
@MainActor
final class Equalizer: ObservableObject {
    static let frequencies: [Float] = [60, 150, 400, 1000, 2400, 6000, 15000]
    static let range: ClosedRange<Float> = -12...12

    let node = AVAudioUnitEQ(numberOfBands: 7)

    @Published var enabled: Bool { didSet { apply(); save() } }
    @Published var gains: [Float] { didSet { apply(); save() } }
    @Published private(set) var preset: EQPreset?

    private let defaults = UserDefaults.standard

    init() {
        enabled = defaults.object(forKey: "eq.enabled") as? Bool ?? true
        let stored = defaults.array(forKey: "eq.gains") as? [Float]
        gains = (stored?.count == 7) ? stored! : EQPreset.flat.gains
        preset = defaults.string(forKey: "eq.preset").flatMap(EQPreset.init(rawValue:))

        for (i, band) in node.bands.enumerated() {
            band.frequency = Self.frequencies[i]
            band.bypass = false
            if i == 0 {
                band.filterType = .lowShelf
            } else if i == node.bands.count - 1 {
                band.filterType = .highShelf
            } else {
                band.filterType = .parametric
                band.bandwidth = 1.0 // octaves
            }
        }
        apply()
    }

    func select(_ preset: EQPreset) {
        gains = preset.gains
        self.preset = preset
        save()
    }

    func setGain(_ value: Float, band: Int) {
        guard gains.indices.contains(band) else { return }
        gains[band] = value
        preset = nil
        save()
    }

    func label(for index: Int) -> String {
        let f = Self.frequencies[index]
        return f >= 1000 ? String(format: f.truncatingRemainder(dividingBy: 1000) == 0 ? "%.0fk" : "%.1fk", f / 1000) : String(format: "%.0f", f)
    }

    private func apply() {
        node.bypass = !enabled
        for (i, band) in node.bands.enumerated() where gains.indices.contains(i) {
            band.gain = gains[i]
        }
        // Headroom so boosts don't clip.
        let maxBoost = gains.max() ?? 0
        node.globalGain = enabled ? -max(0, maxBoost) * 0.6 : 0
    }

    private func save() {
        defaults.set(enabled, forKey: "eq.enabled")
        defaults.set(gains, forKey: "eq.gains")
        defaults.set(preset?.rawValue, forKey: "eq.preset")
    }
}
