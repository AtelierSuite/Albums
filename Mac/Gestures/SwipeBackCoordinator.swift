import AppKit
import SwiftUI

@MainActor
final class SwipeBackPage {
    weak var view: NSView?
    var snapshot: CGImage?
    var snapshotSize: CGSize = .zero
    var hasAppeared = false
    var isSwipeDisabled = false
    var goBack: (() -> Void)?
}

@MainActor
final class SwipeBackContainer {
    weak var view: NSView?
}

extension EnvironmentValues {
    @Entry var swipeBackPage: SwipeBackPage?
}

@MainActor
final class SwipeBackCoordinator {

    static let shared = SwipeBackCoordinator()

    private struct PendingSnapshot {
        let image: CGImage
        let size: CGSize
        let date: Date
    }

    private var containers: [SwipeBackContainer] = []
    private var pages: [SwipeBackPage] = []
    private var pendingSnapshot: PendingSnapshot?
    private var monitor: Any?

    private var candidate: SwipeBackPage?
    private var candidateX: CGFloat = 0.0
    private var candidateY: CGFloat = 0.0
    private var session: SwipeBackSession?
    private var isConsumingMomentum = false

    func containerDidAppear(_ container: SwipeBackContainer) {
        installMonitorIfNeeded()
        if !containers.contains(where: { $0 === container }) {
            containers.append(container)
        }
    }

    func containerDidDisappear(_ container: SwipeBackContainer) {
        containers.removeAll { $0 === container }
    }

    func pageDidAppear(_ page: SwipeBackPage) {
        installMonitorIfNeeded()
        if !page.hasAppeared {
            page.hasAppeared = true
            if let pendingSnapshot, Date().timeIntervalSince(pendingSnapshot.date) < 3.0 {
                page.snapshot = pendingSnapshot.image
                page.snapshotSize = pendingSnapshot.size
            }
            pendingSnapshot = nil
        }
        pages.removeAll { $0 === page }
        pages.append(page)
    }

    func pageDidDisappear(_ page: SwipeBackPage) {
        pages.removeAll { $0 === page }
    }

    private func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .scrollWheel]) { event in
            let consumed = MainActor.assumeIsolated {
                SwipeBackCoordinator.shared.handle(event)
            }
            return consumed ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            captureContainerSnapshot(for: event)
            return false
        case .scrollWheel:
            return handleScroll(event)
        default:
            return false
        }
    }

    private func captureContainerSnapshot(for event: NSEvent) {
        guard session == nil,
              let window = event.window,
              let container = containers.last(where: { container in
                  guard let view = container.view, view.window === window else { return false }
                  return view.convert(view.bounds, to: nil).contains(event.locationInWindow)
              }),
              let view = container.view,
              let image = Self.snapshot(of: view) else { return }
        pendingSnapshot = PendingSnapshot(image: image, size: view.bounds.size, date: Date())
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        if !event.momentumPhase.isEmpty {
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                let wasConsuming = isConsumingMomentum
                isConsumingMomentum = false
                return wasConsuming
            }
            return isConsumingMomentum
        }

        if let session {
            if event.phase.contains(.changed) {
                session.track(delta: fingerDelta(of: event), timestamp: event.timestamp)
                return true
            }
            if event.phase.contains(.ended) {
                self.session = nil
                isConsumingMomentum = true
                session.end()
                return false
            }
            if event.phase.contains(.cancelled) {
                self.session = nil
                session.cancel()
                return false
            }
            return true
        }

        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            isConsumingMomentum = false
            candidate = eligiblePage(for: event)
            candidateX = 0.0
            candidateY = 0.0
            return false
        }

        if event.phase.contains(.changed), let page = candidate {
            candidateX += fingerDelta(of: event)
            candidateY += abs(event.scrollingDeltaY)
            guard abs(candidateX) + candidateY >= 6.0 else { return false }
            candidate = nil
            guard candidateX > 0.0, candidateX > candidateY * 1.5,
                  let session = SwipeBackSession(page: page) else { return false }
            self.session = session
            session.track(delta: candidateX, timestamp: event.timestamp)
            return true
        }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            candidate = nil
        }
        return false
    }

    private func eligiblePage(for event: NSEvent) -> SwipeBackPage? {
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled,
              event.hasPreciseScrollingDeltas,
              let window = event.window,
              let page = pages.last(where: { page in
                  guard let view = page.view, view.window === window else { return false }
                  return view.convert(view.bounds, to: nil).contains(event.locationInWindow)
              }),
              !page.isSwipeDisabled,
              page.goBack != nil else { return nil }
        return page
    }

    private func fingerDelta(of event: NSEvent) -> CGFloat {
        event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
    }

    static func snapshot(of view: NSView) -> CGImage? {
        guard let contentView = view.window?.contentView else { return nil }
        let rect = view.convert(view.bounds, to: contentView)
        guard rect.width > 0.0, rect.height > 0.0,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        contentView.cacheDisplay(in: rect, to: rep)
        return rep.cgImage
    }
}

@MainActor
private final class SwipeBackSession {

    private let page: SwipeBackPage
    private let overlay: SwipeBackOverlayView
    private var translation: CGFloat = 0.0
    private var velocity: CGFloat = 0.0
    private var lastTimestamp: TimeInterval?

    init?(page: SwipeBackPage) {
        guard let view = page.view,
              let contentView = view.window?.contentView,
              let frameView = contentView.superview else { return nil }
        let frame = view.convert(view.bounds, to: frameView)
        let previous = page.snapshotSize == frame.size ? page.snapshot : nil
        self.page = page
        overlay = SwipeBackOverlayView(frame: frame,
                                       previous: previous,
                                       current: SwipeBackCoordinator.snapshot(of: view))
        frameView.addSubview(overlay, positioned: .above, relativeTo: contentView)
        overlay.setTranslation(0.0, animated: false)
    }

    func track(delta: CGFloat, timestamp: TimeInterval) {
        if let lastTimestamp, timestamp > lastTimestamp {
            velocity = delta / CGFloat(timestamp - lastTimestamp)
        }
        lastTimestamp = timestamp
        translation = min(max(translation + delta, 0.0), overlay.bounds.width)
        overlay.setTranslation(translation, animated: false)
    }

    func end() {
        let width = overlay.bounds.width
        let shouldComplete = translation > width * 0.35 || (velocity > 400.0 && translation > 24.0)
        guard shouldComplete else {
            cancel()
            return
        }
        let overlay = overlay
        let page = page
        overlay.setTranslation(width, animated: true) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                page.goBack?()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.15
                    overlay.animator().alphaValue = 0.0
                } completionHandler: {
                    overlay.removeFromSuperview()
                }
            }
        }
    }

    func cancel() {
        let overlay = overlay
        overlay.setTranslation(0.0, animated: true) {
            overlay.removeFromSuperview()
        }
    }
}

private final class SwipeBackOverlayView: NSView {

    private let previousLayer = CALayer()
    private let dimLayer = CALayer()
    private let currentLayer = CALayer()

    init(frame: NSRect, previous: CGImage?, current: CGImage?) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true

        let background = NSColor.windowBackgroundColor
        var backgroundColor: CGColor = background.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            backgroundColor = background.cgColor
        }
        layer?.backgroundColor = backgroundColor

        previousLayer.backgroundColor = backgroundColor
        previousLayer.contents = previous
        previousLayer.contentsGravity = .resize
        dimLayer.backgroundColor = NSColor.black.cgColor
        currentLayer.backgroundColor = backgroundColor
        currentLayer.contents = current
        currentLayer.contentsGravity = .resize
        currentLayer.shadowColor = NSColor.black.cgColor
        currentLayer.shadowOpacity = 0.25
        currentLayer.shadowRadius = 10.0
        currentLayer.shadowOffset = .zero

        layer?.addSublayer(previousLayer)
        layer?.addSublayer(dimLayer)
        layer?.addSublayer(currentLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    func setTranslation(_ translation: CGFloat, animated: Bool, completion: (() -> Void)? = nil) {
        let size = bounds.size
        let progress = size.width > 0.0 ? translation / size.width : 0.0
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.22)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        CATransaction.setCompletionBlock(completion)
        let pageRect = CGRect(origin: .zero, size: size)
        previousLayer.frame = pageRect.offsetBy(dx: (translation - size.width) * 0.3, dy: 0.0)
        dimLayer.frame = pageRect
        dimLayer.opacity = Float(0.12 * (1.0 - progress))
        currentLayer.frame = pageRect.offsetBy(dx: translation, dy: 0.0)
        currentLayer.shadowPath = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        CATransaction.commit()
    }
}
