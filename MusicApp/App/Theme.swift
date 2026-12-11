import SwiftUI
import UIKit

// MARK: - Design tokens

enum Theme {
    static let accent = Color(red: 0.98, green: 0.18, blue: 0.38)
    static let accentSecondary = Color(red: 0.52, green: 0.16, blue: 0.92)
    static let background = Color(red: 0.035, green: 0.035, blue: 0.045)
    static let surface = Color(white: 0.085)
    static let card = Color(white: 0.12)
    static let stroke = Color.white.opacity(0.07)

    static let accentGradient = LinearGradient(colors: [accent, accentSecondary],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Rotating tile colours for genre / browse cards.
    static let tilePalette: [Color] = [
        Color(red: 0.93, green: 0.22, blue: 0.36), Color(red: 0.36, green: 0.27, blue: 0.94),
        Color(red: 0.05, green: 0.62, blue: 0.55), Color(red: 0.96, green: 0.52, blue: 0.13),
        Color(red: 0.12, green: 0.47, blue: 0.93), Color(red: 0.62, green: 0.20, blue: 0.75),
        Color(red: 0.84, green: 0.33, blue: 0.20), Color(red: 0.18, green: 0.62, blue: 0.27),
    ]
}

// MARK: - Motion

/// Central motion tokens. Short and springy for app chrome, softer for large surfaces.
/// Everything collapses to a quick fade when Reduce Motion is on.
enum Motion {
    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    static var snappy: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.82) }
    static var smooth: Animation { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.48, dampingFraction: 0.88) }
    static var bouncy: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.58) }
    static var sheet: Animation { reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.44, dampingFraction: 0.9) }
    static let quick = Animation.easeOut(duration: 0.18)
    static let fade = Animation.easeInOut(duration: 0.25)

    /// Staggered list entrance delay (capped so long lists never wait).
    static func stagger(_ index: Int) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.86).delay(Double(min(index, 12)) * 0.03)
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7) }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Button styles

/// Springy press feedback (scale + dim). Transform / opacity only.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : Motion.bouncy, value: configuration.isPressed)
    }
}

/// Row press highlight used by list rows built on buttons.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.06 : 0))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PillButtonStyle: ButtonStyle {
    var filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 14)
            .foregroundStyle(filled ? Color.white : Theme.accent)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(filled ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.09)))
            }
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke))
            .shadow(color: filled ? Theme.accent.opacity(0.35) : .clear, radius: 14, y: 6)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : Motion.bouncy, value: configuration.isPressed)
    }
}

// MARK: - Modifiers

extension View {
    /// Fades + lifts a view in on first appearance, staggered by index.
    func appearAnimation(index: Int = 0) -> some View { modifier(AppearModifier(index: index)) }

    /// SF Symbol morph on iOS 17+, crossfade on iOS 16.
    func symbolMorph() -> some View { modifier(SymbolMorph()) }

    /// Skeleton shimmer for loading placeholders.
    func shimmer(active: Bool = true) -> some View { modifier(Shimmer(active: active)) }

    func glassCard(cornerRadius: CGFloat = 18) -> some View {
        background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Theme.stroke))
    }
}

private struct AppearModifier: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                withAnimation(Motion.stagger(index)) { shown = true }
            }
    }
}

private struct SymbolMorph: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.contentTransition(.symbolEffect(.replace))
        } else {
            content.transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }
}

private struct Shimmer: ViewModifier {
    var active: Bool
    @State private var phase: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if active && !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .white.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.6)
                            .offset(x: phase * geo.size.width * 1.4)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard active, !reduceMotion else { return }
                withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

// MARK: - Ambient background

/// Slowly drifting colour fields sampled from the artwork (Apple-Music-style).
/// Only transforms animate; colours crossfade on track change.
struct AmbientBackground: View {
    var colors: [Color]
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var palette: [Color] {
        let base = colors.isEmpty ? [Theme.accent, Theme.accentSecondary, Color(white: 0.2)] : colors
        return (0..<3).map { base[$0 % base.count] }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Theme.background
                Circle()
                    .fill(palette[0])
                    .frame(width: w * 1.3, height: w * 1.3)
                    .offset(x: drift ? -w * 0.25 : w * 0.15, y: drift ? -h * 0.28 : -h * 0.12)
                    .animation(blobAnimation(duration: 11), value: drift)
                Circle()
                    .fill(palette[1])
                    .frame(width: w * 1.1, height: w * 1.1)
                    .offset(x: drift ? w * 0.3 : -w * 0.1, y: drift ? h * 0.05 : h * 0.22)
                    .animation(blobAnimation(duration: 14), value: drift)
                Circle()
                    .fill(palette[2])
                    .frame(width: w, height: w)
                    .offset(x: drift ? -w * 0.15 : w * 0.25, y: drift ? h * 0.38 : h * 0.18)
                    .animation(blobAnimation(duration: 17), value: drift)
            }
            .blur(radius: 90)
            .opacity(0.75)
            .overlay(LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.35), .black.opacity(0.7)],
                                    startPoint: .top, endPoint: .bottom))
            .animation(.easeInOut(duration: 0.9), value: colors)
        }
        .ignoresSafeArea()
        .onAppear { if !reduceMotion { drift = true } }
    }

    private func blobAnimation(duration: Double) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: duration).repeatForever(autoreverses: true)
    }
}

// MARK: - Artwork palette

/// Extracts a few representative colours from an image (region averages, boosted saturation).
enum ArtworkPalette {
    static func colors(from image: UIImage) -> [Color] {
        guard let cg = image.cgImage else { return [] }
        let size = 6
        let space = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(data: &pixels, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))

        func average(_ xs: Range<Int>, _ ys: Range<Int>) -> (Double, Double, Double) {
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            for y in ys { for x in xs {
                let i = (y * size + x) * 4
                r += Double(pixels[i]); g += Double(pixels[i + 1]); b += Double(pixels[i + 2]); n += 1
            } }
            return (r / n / 255, g / n / 255, b / n / 255)
        }
        let regions = [average(0..<3, 0..<3), average(3..<6, 2..<5), average(0..<6, 4..<6), average(2..<4, 2..<4)]
        let colors = regions.map { rgb -> Color in
            var (h, s, v) = rgbToHsv(rgb)
            s = min(1, s * 1.35 + 0.08)
            v = min(0.85, max(0.32, v * 1.1))
            return Color(hue: h, saturation: s, brightness: v)
        }
        return colors
    }

    private static func rgbToHsv(_ c: (Double, Double, Double)) -> (Double, Double, Double) {
        let (r, g, b) = c
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }
}
