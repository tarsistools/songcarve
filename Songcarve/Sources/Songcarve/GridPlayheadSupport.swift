import SwiftUI
import AppKit
import AVFoundation
import CoreVideo
import QuartzCore
import SongcarveCore

// MARK: - Grid geometry & timing math

enum GridLayout {
    static let barsPerRow = 4
    static let rowHeight: CGFloat = 90
    static let rowSpacing: CGFloat = 12
    static var rowPitch: CGFloat { rowHeight + rowSpacing }
    static let horizontalPadding: CGFloat = 16
    static let topPadding: CGFloat = 16
    static let bottomPadding: CGFloat = 60

    static let cardGap: CGFloat = 11
    static let cardHorizontalPadding: CGFloat = 6
    static let beatGap: CGFloat = 3

    static func beatIndex(song: Song, time: Double) -> Int {
        let count = song.beatCount
        guard count > 0 else { return 0 }
        let raw = time < 0 ? 0 : song.beatIndex(at: time)
        return max(0, min(count - 1, raw))
    }

    /// Continuous beat position: integer part = beat index, fraction = progress inside that beat
    /// (derived from the real beat times / durations of the analysis).
    static func continuousBeatPosition(song: Song, time: Double) -> Double {
        let count = song.beatCount
        guard count > 0 else { return 0 }
        let idx = beatIndex(song: song, time: time)
        let start = song.beatTime(idx)
        let duration = max(0.05, song.beatDuration(idx))
        let fraction = time < start ? 0 : max(0, min(1, (time - start) / duration))
        return min(Double(count), Double(idx) + fraction)
    }

    /// Vertical scroll offset that keeps the active row gliding progressively upward from the first third
    /// of the viewport, with no jumps between rows.
    static func targetScrollOffset(song: Song, rowSpan: Int, rowCount: Int,
                                   time: Double, viewportHeight: CGFloat) -> CGFloat? {
        guard song.beatCount > 0, rowSpan > 0, rowCount > 0, viewportHeight > 1 else { return nil }
        let beatPosition = continuousBeatPosition(song: song, time: time)
        let maxRowPosition = max(0, Double(rowCount) - 0.0001)
        let rowPosition = min(max(0, beatPosition / Double(rowSpan)), maxRowPosition)
        let rowIndex = floor(rowPosition)
        let rowFraction = CGFloat(rowPosition - rowIndex)

        let pitch = rowPitch
        // The active row starts within the first third and drifts up one full row pitch over its
        // duration; because the offset is continuous, the next row arrives at the same point with no jump.
        let anchorStart = max(viewportHeight * 0.20, pitch - 30)
        let rowTop = topPadding + CGFloat(rowIndex) * pitch
        let desiredViewportY = anchorStart - rowFraction * pitch
        let target = rowTop - desiredViewportY

        // LazyVStack has `rowCount` rows plus the bottom spacer, so there are `rowCount` row gaps.
        let contentHeight = topPadding + CGFloat(rowCount) * (rowHeight + rowSpacing) + bottomPadding
        let maxOffset = max(0, contentHeight - viewportHeight)
        return min(max(0, target), maxOffset)
    }

    struct PlayheadSample {
        let point: CGPoint
        let beatIndex: Int
        let beatFraction: CGFloat
    }

    /// Continuous position of the playhead line inside the grid content coordinates (top-left origin).
    static func playheadSample(song: Song, rowSpan: Int, rowCount: Int,
                               time: Double, width: CGFloat) -> PlayheadSample? {
        let beatCount = song.beatCount
        guard beatCount > 0, rowSpan > 1, width > 1 else { return nil }
        let idx = beatIndex(song: song, time: time)
        let start = song.beatTime(idx)
        let duration = max(0.05, song.beatDuration(idx))
        let fraction: CGFloat
        if time < start {
            fraction = 0
        } else {
            fraction = max(0, min(1, CGFloat((time - start) / duration)))
        }

        let row = idx / rowSpan
        guard row < rowCount else { return nil }
        let beatsPerBar = max(1, song.beatsPerBar)
        let localBeat = idx % rowSpan
        let col = localBeat / beatsPerBar
        let b = localBeat % beatsPerBar
        guard col < barsPerRow else { return nil }

        let cardWidth = (width - cardGap * CGFloat(barsPerRow - 1)) / CGFloat(barsPerRow)
        let usableWidth = cardWidth - cardHorizontalPadding * 2 - beatGap * CGFloat(beatsPerBar - 1)
        let cellWidth = max(1, usableWidth / CGFloat(beatsPerBar))
        let cardX = CGFloat(col) * (cardWidth + cardGap)
        let cellLeft = cardX + cardHorizontalPadding + CGFloat(b) * (cellWidth + beatGap)

        let endX: CGFloat
        if b < beatsPerBar - 1, idx + 1 < beatCount {
            endX = cellLeft + cellWidth + beatGap
        } else if col < barsPerRow - 1, idx + 1 < beatCount, (idx + 1) / rowSpan == row {
            let nextCardX = CGFloat(col + 1) * (cardWidth + cardGap)
            endX = nextCardX + cardHorizontalPadding
        } else {
            endX = cellLeft + cellWidth
        }
        let x = cellLeft + fraction * (endX - cellLeft)
        let y = CGFloat(row) * rowPitch + rowHeight / 2
        return PlayheadSample(point: CGPoint(x: x, y: y), beatIndex: idx, beatFraction: fraction)
    }
}

// MARK: - Beat tracker (isolated, display-synced)

/// Isolated beat observer: publishes only beat changes to the grid (≈2 Hz) while reading the audio clock
/// against the actual display presentation time at ~60 fps. The grid body itself no longer observes
/// `PlayerEngine` and therefore does not re-render on every 30 Hz time update.
struct GridBeatTracker: View {
    @ObservedObject var player: PlayerEngine
    let song: Song
    let onBeat: @MainActor (Int) -> Void

    var body: some View {
        Group {
            if player.isPlaying {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { timeline in
                    tracker(time: player.playheadTime(at: PlayerEngine.displayHostTime(for: timeline.date)))
                }
            } else {
                tracker(time: player.playheadTime())
            }
        }
        .frame(width: 1, height: 1)
        .allowsHitTesting(false)
    }

    private func tracker(time: Double) -> some View {
        let idx = GridLayout.beatIndex(song: song, time: time)
        return Color.clear
            .onChange(of: idx, initial: true) { _, newValue in
                onBeat(newValue)
            }
    }
}

// MARK: - Smooth playhead line overlay

struct GridPlayheadOverlay: View {
    @ObservedObject var player: PlayerEngine
    let song: Song
    let rowSpan: Int
    let rowCount: Int

    var body: some View {
        GeometryReader { geo in
            Group {
                if player.isPlaying {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { timeline in
                        cursor(time: player.playheadTime(at: PlayerEngine.displayHostTime(for: timeline.date)),
                               width: geo.size.width)
                    }
                } else {
                    cursor(time: player.playheadTime(), width: geo.size.width)
                }
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func cursor(time: Double, width: CGFloat) -> some View {
        if let sample = GridLayout.playheadSample(song: song, rowSpan: rowSpan, rowCount: rowCount,
                                                  time: time, width: width) {
            let beatsPerBar = max(1, song.beatsPerBar)
            let isDownbeat = sample.beatIndex % beatsPerBar == 0
            // Downbeat pulse: starts exactly at the beat start (beatFraction == 0) and decays fast.
            let pulse: CGFloat = isDownbeat ? max(0, 1 - sample.beatFraction * 3.2) : 0
            GridCursorLine(height: GridLayout.rowHeight - 12, pulse: pulse, isDownbeat: isDownbeat)
                .position(x: sample.point.x, y: sample.point.y)
        }
    }
}

private struct GridCursorLine: View {
    let height: CGFloat
    let pulse: CGFloat
    let isDownbeat: Bool

    var body: some View {
        ZStack(alignment: .top) {
            if pulse > 0.01 {
                Circle()
                    .stroke(Theme.brassBright.opacity(0.55 * pulse), lineWidth: 2)
                    .frame(width: 12 + 26 * (1 - pulse), height: 12 + 26 * (1 - pulse))
                    .offset(y: -8 - 13 * (1 - pulse))
            }
            Capsule()
                .fill(Theme.brassBright.opacity(0.32))
                .frame(width: 7, height: height)
                .blur(radius: 4)
            Capsule()
                .fill(isDownbeat ? Theme.amber.opacity(0.95) : Theme.brassBright.opacity(0.92))
                .frame(width: isDownbeat ? 4.0 : 3.2, height: height)
            Capsule()
                .fill(Color.white)
                .frame(width: 1.4, height: height)
            Circle()
                .fill(isDownbeat ? Theme.amber : Color.white)
                .frame(width: isDownbeat ? 7.5 : 5.5, height: isDownbeat ? 7.5 : 5.5)
                .shadow(color: Theme.brassBright.opacity(0.95), radius: isDownbeat ? 7 : 4)
                .offset(y: -1.5)
        }
        .frame(width: 12, height: height)
        .shadow(color: Theme.brassBright.opacity(0.8), radius: isDownbeat ? 8 : 5, x: 0, y: 0)
    }
}

// MARK: - Progressive scroll driver (CVDisplayLink + audio clock)

struct GridScrollRequest: Equatable {
    var id: Int = 0
    var animated: Bool = false
}

/// Lightweight bridge that finds the enclosing NSScrollView of the SwiftUI ScrollView and moves its clip view
/// on display refresh using the audio clock. It never re-renders the SwiftUI grid, uses CVDisplayLink instead
/// of a timer, and yields to manual user scrolling (then glides gently back).
struct GridScrollDriver: NSViewRepresentable {
    typealias OffsetProvider = @MainActor (Double, CGFloat) -> CGFloat?
    typealias PlayingProvider = @MainActor () -> Bool

    final class DriverView: NSView {
        var onResolve: (() -> Void)?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            DispatchQueue.main.async { [weak self] in self?.onResolve?() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.onResolve?() }
        }
    }

    let request: GridScrollRequest
    let autoOffset: OffsetProvider?
    let isPlayingProvider: PlayingProvider?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> DriverView {
        let view = DriverView()
        let coordinator = context.coordinator
        view.onResolve = { [weak coordinator, weak view] in
            guard let coordinator, let view else { return }
            MainActor.assumeIsolated {
                coordinator.resolve(from: view)
            }
        }
        return view
    }

    func updateNSView(_ nsView: DriverView, context: Context) {
        let coordinator = context.coordinator
        coordinator.autoOffset = autoOffset
        coordinator.isPlayingProvider = isPlayingProvider
        if coordinator.lastRequestID != request.id {
            coordinator.lastRequestID = request.id
            coordinator.setPendingRequest(animated: request.animated)
        }
        coordinator.resolve(from: nsView)
    }

    static func dismantleNSView(_ nsView: DriverView, coordinator: Coordinator) {
        coordinator.stop()
    }

    /// CVDisplayLink wrapper; the callback runs on a background thread and we hop to the main actor with
    /// the predicted display host time.
    private final class DisplayLink {
        private var link: CVDisplayLink?
        var onFrame: ((Double) -> Void)?

        func start() {
            guard link == nil else { return }
            var created: CVDisplayLink?
            CVDisplayLinkCreateWithActiveCGDisplays(&created)
            guard let created else { return }
            let callback: CVDisplayLinkOutputCallback = { _, _, inOutputTime, _, _, userInfo in
                guard let userInfo else { return kCVReturnSuccess }
                let driver = Unmanaged<DisplayLink>.fromOpaque(userInfo).takeUnretainedValue()
                let host = AVAudioTime.seconds(forHostTime: inOutputTime.pointee.hostTime)
                driver.onFrame?(host)
                return kCVReturnSuccess
            }
            CVDisplayLinkSetOutputCallback(created, callback, Unmanaged.passUnretained(self).toOpaque())
            CVDisplayLinkStart(created)
            link = created
        }

        func stop() {
            if let link { CVDisplayLinkStop(link) }
            link = nil
        }

        deinit { stop() }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var scrollView: NSScrollView?
        var autoOffset: OffsetProvider?
        var isPlayingProvider: PlayingProvider?
        var lastRequestID = -1
        private var hasPendingRequest = false
        private var pendingAnimated = false
        private var resumeGlide = false
        private var lastPlaying = false
        private var animationStart: Double?
        private var animationFrom: CGFloat = 0
        private var animationDuration: Double = 0.4
        private var displayLink: DisplayLink?
        private var observers: [NSObjectProtocol] = []
        private var manualScrollActive = false
        private var manualResumeAt: Double?
        private var lastAppliedOffset: CGFloat?

        func setPendingRequest(animated: Bool) {
            hasPendingRequest = true
            pendingAnimated = animated
            manualScrollActive = false
            manualResumeAt = nil
            animationStart = nil
        }

        func resolve(from view: NSView) {
            guard scrollView == nil else { return }
            var ancestor = view.superview
            while let current = ancestor {
                if let enclosing = current as? NSScrollView {
                    scrollView = enclosing
                    startDisplayLink()
                    observeManualScroll(enclosing)
                    return
                }
                ancestor = current.superview
            }
        }

        private func startDisplayLink() {
            guard displayLink == nil else { return }
            let link = DisplayLink()
            link.onFrame = { [weak self] hostTime in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.tick(hostTime: hostTime)
                    }
                }
            }
            displayLink = link
            link.start()
        }

        private func observeManualScroll(_ scrollView: NSScrollView) {
            let center = NotificationCenter.default
            let start = center.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.beginManualScroll() }
            }
            let end = center.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.endManualScroll() }
            }
            observers = [start, end]
        }

        private func beginManualScroll() {
            manualScrollActive = true
            manualResumeAt = nil
            animationStart = nil
        }

        private func endManualScroll() {
            manualScrollActive = false
            let playing = isPlayingProvider?() ?? false
            manualResumeAt = playing ? CACurrentMediaTime() + 1.4 : nil
        }

        func stop() {
            displayLink?.stop()
            displayLink = nil
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            scrollView = nil
        }

        private func tick(hostTime: Double) {
            guard let scrollView, scrollView.documentView != nil else { return }
            let playing = isPlayingProvider?() ?? false
            if playing && !lastPlaying { resumeGlide = true }
            lastPlaying = playing
            guard playing || hasPendingRequest || animationStart != nil || resumeGlide || manualResumeAt != nil else { return }
            let clip = scrollView.contentView
            let viewportHeight = clip.bounds.height
            guard viewportHeight > 1 else { return }
            let now = CACurrentMediaTime()
            let currentY = clip.bounds.origin.y

            if manualScrollActive {
                lastAppliedOffset = currentY
                return
            }
            if let resumeAt = manualResumeAt {
                if now < resumeAt {
                    lastAppliedOffset = currentY
                    return
                }
                manualResumeAt = nil
                if !playing {
                    lastAppliedOffset = currentY
                    return
                }
                animationStart = now
                animationFrom = currentY
                animationDuration = 0.7
            }
            // Detect a manual scroll / wheel movement (the clip origin differs from what we last applied).
            if let expected = lastAppliedOffset, animationStart == nil, hasPendingRequest == false,
               abs(currentY - expected) > 2.5 {
                animationStart = nil
                manualResumeAt = playing ? now + 1.2 : nil
                lastAppliedOffset = currentY
                return
            }

            if hasPendingRequest {
                hasPendingRequest = false
                if pendingAnimated {
                    animationStart = now
                    animationFrom = currentY
                    animationDuration = 0.4
                } else {
                    animationStart = nil
                    if let target = autoOffset?(hostTime, viewportHeight) {
                        apply(target, to: scrollView)
                    }
                    return
                }
            }
            if resumeGlide {
                resumeGlide = false
                if animationStart == nil {
                    animationStart = now
                    animationFrom = currentY
                    animationDuration = 0.3
                }
            }

            guard let target = autoOffset?(hostTime, viewportHeight) else { return }
            if let start = animationStart {
                let progress = min(1, max(0, (now - start) / max(0.01, animationDuration)))
                let smooth = progress * progress * (3 - 2 * progress)
                let value = animationFrom + (target - animationFrom) * CGFloat(smooth)
                apply(value, to: scrollView)
                if progress >= 1 { animationStart = nil }
            } else if playing {
                apply(target, to: scrollView)
            }
        }

        private func apply(_ offset: CGFloat, to scrollView: NSScrollView) {
            guard let document = scrollView.documentView else { return }
            let clip = scrollView.contentView
            let maxY = max(0, document.frame.height - clip.bounds.height)
            let clamped = min(max(0, offset), maxY)
            if abs(clamped - clip.bounds.origin.y) > 0.005 {
                clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: clamped))
                scrollView.reflectScrolledClipView(clip)
            }
            lastAppliedOffset = clip.bounds.origin.y
        }
    }
}
