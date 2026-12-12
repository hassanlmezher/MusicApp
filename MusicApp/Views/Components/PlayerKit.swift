import SwiftUI

// MARK: - Sleep timer

/// Pauses playback after a delay, or when the current song ends.
@MainActor
final class SleepTimer: ObservableObject {
    static let shared = SleepTimer()

    enum Mode: Equatable { case off, minutes(Int), endOfTrack }

    @Published private(set) var mode: Mode = .off
    @Published private(set) var fireDate: Date?
    @Published private(set) var remaining: TimeInterval = 0

    private var ticker: Timer?
    private var watchedTrackID: String?
    private weak var player: PlayerController?

    var isActive: Bool { mode != .off }

    var shortLabel: String {
        switch mode {
        case .off: return "Sleep"
        case .endOfTrack: return "End of song"
        case .minutes:
            let m = Int(remaining) / 60, s = Int(remaining) % 60
            return m >= 1 ? "\(m)m" : "\(s)s"
        }
    }

    func set(_ mode: Mode, player: PlayerController) {
        self.player = player
        self.mode = mode
        ticker?.invalidate()
        ticker = nil
        fireDate = nil
        watchedTrackID = nil
        switch mode {
        case .off:
            remaining = 0
            return
        case .minutes(let m):
            fireDate = Date().addingTimeInterval(TimeInterval(m * 60))
            remaining = TimeInterval(m * 60)
        case .endOfTrack:
            watchedTrackID = player.current?.id
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        guard let player else {
            ticker?.invalidate()
            ticker = nil
            mode = .off
            return
        }
        switch mode {
        case .off: break
        case .minutes:
            remaining = max(0, (fireDate ?? Date()).timeIntervalSinceNow)
            if remaining <= 0 { fire(player) }
        case .endOfTrack:
            let clock = player.clock
            let changed = watchedTrackID != nil && player.current?.id != watchedTrackID
            if changed || (clock.duration > 0 && clock.duration - clock.currentTime < 1.2) { fire(player) }
        }
    }

    private func fire(_ player: PlayerController) {
        if player.isPlaying { player.pause() }
        Haptics.success()
        set(.off, player: player)
    }
}

// MARK: - Waveform scrubber

/// Seekable waveform. Bar heights are derived from the track id so each song has its own shape;
/// bars near the playhead breathe while music plays (TimelineView, paused when idle).
/// Dragging lifts the waveform, ticks a light haptic every few bars and previews the time.
struct WaveformScrubber: View {
    let trackID: String
    @ObservedObject var clock: PlaybackClock
    var isPlaying: Bool
    var tint: Color = .white
    var onSeek: (Double) -> Void

    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var lastTickBar = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let barCount = 52
    private static let tickEvery = 4
    private var shown: Double { dragging ? dragValue : clock.currentTime }

    private var heights: [CGFloat] {
        // djb2 hash of the id: stable across launches, unlike hashValue.
        var seed = trackID.utf8.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1) }
        return (0..<Self.barCount).map { i in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let noise = CGFloat((seed >> 33) % 1000) / 1000
            let envelope = 0.55 + 0.45 * sin(CGFloat(i) / CGFloat(Self.barCount) * .pi)
            return max(0.16, min(1, (0.25 + noise * 0.75) * envelope))
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let fraction = clock.duration > 0 ? min(1, max(0, shown / clock.duration)) : 0
                let hs = heights
                let spacing: CGFloat = 2.4
                let barW = max(1.5, (geo.size.width - spacing * CGFloat(Self.barCount - 1)) / CGFloat(Self.barCount))
                let headIndex = Int(fraction * Double(Self.barCount))
                let breathing = isPlaying && !dragging && !reduceMotion
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !breathing)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    HStack(alignment: .center, spacing: spacing) {
                        ForEach(0..<Self.barCount, id: \.self) { i in
                            let played = Double(i) / Double(Self.barCount) < fraction
                            let distance = abs(i - headIndex)
                            let breathe: CGFloat = breathing && distance < 4
                                ? 1 + 0.16 * CGFloat(sin(t * 7 + Double(i) * 0.9)) * CGFloat(4 - distance) / 4
                                : 1
                            Capsule()
                                .fill(played ? tint : tint.opacity(0.24))
                                .frame(width: barW, height: geo.size.height * hs[i])
                                .scaleEffect(y: breathe)
                                .scaleEffect(y: dragging && distance < 3 ? 1.25 : 1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(y: dragging ? 1.12 : 1)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if !dragging {
                                Haptics.soft()
                                lastTickBar = -1
                            }
                            dragging = true
                            let f = max(0, min(1, v.location.x / max(1, geo.size.width)))
                            dragValue = f * clock.duration
                            // Tactile ticks while scrubbing, a light one every few bars.
                            let bar = Int(f * Double(Self.barCount)) / Self.tickEvery
                            if bar != lastTickBar {
                                if lastTickBar >= 0 { Haptics.selection() }
                                lastTickBar = bar
                            }
                        }
                        .onEnded { _ in
                            onSeek(dragValue)
                            Haptics.tap()
                            dragging = false
                        }
                )
                .animation(Motion.snappy, value: dragging)
                .animation(dragging ? .interactiveSpring(response: 0.18, dampingFraction: 0.86) : .linear(duration: 0.25),
                           value: fraction)
            }
            .frame(height: 34)
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(shown.mmss) of \(clock.duration.mmss)")
            .accessibilityAdjustableAction { direction in
                let step = max(5, clock.duration / 20)
                onSeek(min(clock.duration, max(0, clock.currentTime + (direction == .increment ? step : -step))))
            }
            .accessibilityIdentifier("scrubber")

            HStack {
                Text(shown.mmss)
                    .scaleEffect(dragging ? 1.18 : 1, anchor: .leading)
                Spacer()
                Text("-" + max(0, clock.duration - shown).mmss)
            }
            .font(.caption2.monospacedDigit().weight(.semibold))
            .foregroundStyle(dragging ? .primary : .secondary)
            .animation(Motion.snappy, value: dragging)
        }
    }
}

// MARK: - Chips

/// Frosted chip with an SF Symbol and label, used in the player and filters.
struct ChipButton: View {
    let symbol: String?
    let title: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: {
            Haptics.selection()
            action()
        }) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .bold)).symbolMorph()
                }
                Text(title).font(.system(size: 13, weight: .semibold)).contentTransition(.numericText())
            }
            .glassChip(active: active)
            .animation(Motion.snappy, value: active)
        }
        .buttonStyle(PressableStyle(scale: 0.92))
    }
}

/// "Devices" chip that opens the system AirPlay picker on tap.
struct DevicesChip: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "airplayaudio").font(.system(size: 12, weight: .bold))
            Text("Devices").font(.system(size: 13, weight: .semibold))
        }
        .glassChip()
        .overlay(AirPlayButton().opacity(0.02))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Devices")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Floating tab bar

enum AppTab: Int, CaseIterable, Identifiable {
    case home, search, library
    var id: Int { rawValue }
    var title: String { ["Home", "Search", "Library"][rawValue] }
    var symbol: String { ["house.fill", "magnifyingglass", "square.stack.fill"][rawValue] }
}

struct FloatingTabBar: View {
    @Binding var selection: AppTab
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(Motion.snappy) { selection = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .scaleEffect(selected ? 1.08 : 1)
                        Text(tab.title).font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(selected ? Color.white : Color.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selected {
                            Capsule().fill(Color.white.opacity(0.12))
                                .matchedGeometryEffect(id: "tab", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                .accessibilityIdentifier("tab-\(tab.title)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Capsule().fill(Theme.background.opacity(0.55)))
        .overlay(Capsule().stroke(Color.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }
}

// MARK: - Car mode

/// Oversized, glanceable controls for use on a dashboard mount.
struct CarModeView: View {
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss
    @State private var palette: [Color] = []

    var body: some View {
        ZStack {
            AmbientBackground(colors: palette)
            VStack(spacing: 0) {
                HStack {
                    Label("Car mode", systemImage: "car.fill")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.headline)
                        .glassChip()
                        .accessibilityIdentifier("closeCarMode")
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                Spacer()
                if let track = player.current {
                    ArtworkView(track: track, large: true, cornerRadius: 20)
                        .frame(width: 150, height: 150)
                        .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                    Text(track.title)
                        .font(.display(40))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 26)
                        .padding(.horizontal, 24)
                    Text(track.artist)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.top, 4)
                }
                Spacer()

                HStack(spacing: 0) {
                    carButton("backward.fill", size: 40) { player.previous() }
                    Button {
                        Haptics.medium()
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 54, weight: .bold))
                            .foregroundStyle(.black)
                            .symbolMorph()
                            .frame(width: 140, height: 140)
                            .background(Circle().fill(.white))
                    }
                    .buttonStyle(PressableStyle(scale: 0.9))
                    .frame(maxWidth: .infinity)
                    carButton("forward.fill", size: 40) { player.next() }
                }
                .padding(.horizontal, 16)

                HStack(spacing: 14) {
                    wideButton("gobackward.10", "10s") { player.seek(to: max(0, player.clock.currentTime - 10)) }
                    wideButton("goforward.10", "10s") { player.seek(to: min(player.clock.duration, player.clock.currentTime + 10)) }
                }
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 30)
            }
        }
        .preferredColorScheme(.dark)
        .task(id: player.current?.id) {
            guard let track = player.current else { return }
            let colors = await ImageLoader.shared.palette(for: track)
            withAnimation(.easeInOut(duration: 0.9)) { palette = colors }
        }
    }

    private func carButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 110)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.85))
        .foregroundStyle(.white)
    }

    private func wideButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .foregroundStyle(.white)
    }
}
