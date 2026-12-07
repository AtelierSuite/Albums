import AppKit
import SwiftUI

@MainActor
final class SwipeBackPage {
    weak var view: NSView?
    var isSwipeDisabled = false
    var goBack: (() -> Void)?
}

struct SwipeBackSnapshot {
    let image: CGImage
    let size: CGSize
}

@MainActor
final class SwipeBackContainer {
    weak var view: NSView?
    weak var window: NSWindow?
    var depth = 0
    var snapshots: [SwipeBackSnapshot?] = []
}

extension EnvironmentValues {
    @Entry var swipeBackPage: SwipeBackPage?
}

@MainActor
final class SwipeBackCoordinator {

    static let shared = SwipeBackCoordinator()

    private struct PendingSnapshot {
        let snapshot: SwipeBackSnapshot
        let rect: CGRect
        let depth: Int
        let date: Date
        weak var window: NSWindow?
        weak var container: SwipeBackContainer?
    }

    private var containers: [SwipeBackContainer] = []
    private var pages: [SwipeBackPage] = []
    private var pendingSnapshot: PendingSnapshot?
    private var monitor: Any?
    private var transitionOverlay: SwipeBackOverlayView?
    private var suppressesNextTransition = false

    private var candidate: SwipeBackPage?
    private var candidateX: CGFloat = 0.0
    private var candidateY: CGFloat = 0.0
    private var session: SwipeBackSession?
    private var isConsumingMomentum = false

    func containerDidAppear(_ container: SwipeBackContainer, depth: Int) {
        installMonitorIfNeeded()
        if !containers.contains(where: { $0 === container }) {
            containers.append(container)
        }
        if container.snapshots.count != depth {
            container.snapshots = Array(repeating: nil, count: depth)
        }
        container.depth = depth
    }

    func containerDidDisappear(_ container: SwipeBackContainer) {
        containers.removeAll { $0 === container }
    }

    func container(_ container: SwipeBackContainer, didChangeDepthFrom oldDepth: Int, to newDepth: Int) {
        container.depth = newDepth
        let pending = takePendingSnapshot(for: container, depth: oldDepth)
        let animates = !suppressesNextTransition && session == nil
        suppressesNextTransition = false

        if newDepth > oldDepth {
            container.snapshots = Array(container.snapshots.prefix(oldDepth))
            container.snapshots += Array(repeating: nil, count: oldDepth - container.snapshots.count)
            container.snapshots.append(pending?.snapshot)
            container.snapshots += Array(repeating: nil, count: newDepth - oldDepth - 1)
            if animates, newDepth == oldDepth + 1, let pending, let window = pending.window {
                animatePush(in: window, rect: pending.rect, from: pending.snapshot)
            }
        } else if newDepth < oldDepth {
            let revealed = newDepth < container.snapshots.count ? container.snapshots[newDepth] : nil
            container.snapshots = Array(container.snapshots.prefix(newDepth))
            if animates, newDepth == oldDepth - 1, let pending, let window = pending.window {
                animatePop(in: window, rect: pending.rect, from: pending.snapshot, revealing: revealed)
            }
        }
    }

    func pageDidAppear(_ page: SwipeBackPage) {
        installMonitorIfNeeded()
        pages.removeAll { $0 === page }
        pages.append(page)
    }

    func pageDidDisappear(_ page: SwipeBackPage) {
        pages.removeAll { $0 === page }
    }

    func prepareForBack(from page: SwipeBackPage) {
        guard let view = page.view,
              let window = view.window,
              let container = container(in: window) else { return }
        captureSnapshot(of: view, in: container)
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
            captureSnapshot(for: event)
            return false
        case .scrollWheel:
            return handleScroll(event)
        default:
            return false
        }
    }

    private func container(in window: NSWindow) -> SwipeBackContainer? {
        containers.last { $0.window === window }
    }

    private func topPage(in window: NSWindow, at location: CGPoint) -> SwipeBackPage? {
        pages.last { page in
            guard let view = page.view, view.window === window else { return false }
            return view.convert(view.bounds, to: nil).contains(location)
        }
    }

    private func captureSnapshot(for event: NSEvent) {
        guard session == nil, transitionOverlay == nil,
              let window = event.window,
              let container = container(in: window) else { return }
        let view: NSView
        if container.depth > 0 {
            guard let pageView = topPage(in: window, at: event.locationInWindow)?.view else { return }
            view = pageView
        } else {
            guard let containerView = container.view, containerView.window === window,
                  containerView.convert(containerView.bounds, to: nil).contains(event.locationInWindow) else { return }
            view = containerView
        }
        captureSnapshot(of: view, in: container)
    }

    private func captureSnapshot(of view: NSView, in container: SwipeBackContainer) {
        guard let window = view.window else { return }
        let rect = view.convert(view.bounds, to: nil)
        guard let image = Self.snapshot(of: rect, in: window) else { return }
        pendingSnapshot = PendingSnapshot(snapshot: SwipeBackSnapshot(image: image, size: rect.size),
                                          rect: rect,
                                          depth: container.depth,
                                          date: Date(),
                                          window: window,
                                          container: container)
    }

    private func takePendingSnapshot(for container: SwipeBackContainer, depth: Int) -> PendingSnapshot? {
        defer { pendingSnapshot = nil }
        guard let pendingSnapshot, pendingSnapshot.container === container,
              pendingSnapshot.depth == depth,
              Date().timeIntervalSince(pendingSnapshot.date) < 30.0 else { return nil }
        return pendingSnapshot
    }

    private func animatePush(in window: NSWindow, rect: CGRect, from previous: SwipeBackSnapshot) {
        guard let overlay = makeTransitionOverlay(in: window, rect: rect, previous: previous.image, current: nil) else {
            return
        }
        overlay.setTranslation(overlay.bounds.width, animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard self?.transitionOverlay === overlay else { return }
            overlay.setCurrent(Self.snapshot(of: rect, in: window))
            overlay.setTranslation(0.0, animated: true, duration: 0.3) {
                self?.removeTransitionOverlay(overlay)
            }
            self?.refreshWhileAnimating(overlay, rect: rect, in: window) { overlay.setCurrent($0) }
        }
    }

    private func animatePop(in window: NSWindow,
                            rect: CGRect,
                            from current: SwipeBackSnapshot,
                            revealing previous: SwipeBackSnapshot?) {
        let previousImage = previous?.size == rect.size ? previous?.image : nil
        guard let overlay = makeTransitionOverlay(in: window, rect: rect, previous: previousImage, current: current.image) else {
            return
        }
        overlay.setTranslation(0.0, animated: false)
        DispatchQueue.main.async { [weak self] in
            guard self?.transitionOverlay === overlay else { return }
            overlay.setTranslation(overlay.bounds.width, animated: true, duration: 0.3) {
                self?.removeTransitionOverlay(overlay)
            }
            self?.refreshWhileAnimating(overlay, rect: rect, in: window) { overlay.setPrevious($0) }
        }
    }

    private func refreshWhileAnimating(_ overlay: SwipeBackOverlayView,
                                       rect: CGRect,
                                       in window: NSWindow,
                                       update: @escaping @MainActor (CGImage?) -> Void) {
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(60))
                guard self?.transitionOverlay === overlay else { return }
                update(Self.snapshot(of: rect, in: window))
            }
        }
    }

    private func makeTransitionOverlay(in window: NSWindow,
                                       rect: CGRect,
                                       previous: CGImage?,
                                       current: CGImage?) -> SwipeBackOverlayView? {
        if let transitionOverlay {
            removeTransitionOverlay(transitionOverlay)
        }
        guard let overlay = Self.addOverlay(in: window, rect: rect, previous: previous, current: current) else {
            return nil
        }
        transitionOverlay = overlay
        return overlay
    }

    private func removeTransitionOverlay(_ overlay: SwipeBackOverlayView) {
        overlay.removeFromSuperview()
        if transitionOverlay === overlay {
            transitionOverlay = nil
        }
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
                session.end { [weak self] in
                    self?.suppressesNextTransition = true
                }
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
                  let window = page.view?.window else { return false }
            if let transitionOverlay {
                removeTransitionOverlay(transitionOverlay)
            }
            let previous = container(in: window).flatMap { container -> SwipeBackSnapshot? in
                container.depth > 0 && container.depth <= container.snapshots.count
                    ? container.snapshots[container.depth - 1] : nil
            }
            guard let session = SwipeBackSession(page: page, previous: previous) else { return false }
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
              let page = topPage(in: window, at: event.locationInWindow),
              !page.isSwipeDisabled,
              page.goBack != nil else { return nil }
        return page
    }

    private func fingerDelta(of event: NSEvent) -> CGFloat {
        event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
    }

    static func snapshot(of rect: CGRect, in window: NSWindow) -> CGImage? {
        guard let contentView = window.contentView else { return nil }
        let rect = contentView.convert(rect, from: nil)
        guard rect.width > 0.0, rect.height > 0.0,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        contentView.cacheDisplay(in: rect, to: rep)
        return rep.cgImage
    }

    fileprivate static func addOverlay(in window: NSWindow,
                                       rect: CGRect,
                                       previous: CGImage?,
                                       current: CGImage?) -> SwipeBackOverlayView? {
        guard let contentView = window.contentView,
              let frameView = contentView.superview else { return nil }
        let overlay = SwipeBackOverlayView(frame: frameView.convert(rect, from: nil),
                                           previous: previous,
                                           current: current)
        frameView.addSubview(overlay, positioned: .above, relativeTo: contentView)
        return overlay
    }
}

@MainActor
private final class SwipeBackSession {

    private let page: SwipeBackPage
    private let overlay: SwipeBackOverlayView
    private var translation: CGFloat = 0.0
    private var velocity: CGFloat = 0.0
    private var lastTimestamp: TimeInterval?

    init?(page: SwipeBackPage, previous: SwipeBackSnapshot?) {
        guard let view = page.view, let window = view.window else { return nil }
        let rect = view.convert(view.bounds, to: nil)
        let previousImage = previous?.size == rect.size ? previous?.image : nil
        guard let overlay = SwipeBackCoordinator.addOverlay(in: window,
                                                            rect: rect,
                                                            previous: previousImage,
                                                            current: SwipeBackCoordinator.snapshot(of: rect, in: window)) else {
            return nil
        }
        self.page = page
        self.overlay = overlay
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

    func end(willGoBack: @escaping () -> Void) {
        let width = overlay.bounds.width
        let shouldComplete = translation > width * 0.35 || (velocity > 400.0 && translation > 24.0)
        guard shouldComplete else {
            cancel()
            return
        }
        let overlay = overlay
        let page = page
        overlay.setTranslation(width, animated: true) {
            willGoBack()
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

final class SwipeBackOverlayView: NSView {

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

    func setPrevious(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previousLayer.contents = image
        CATransaction.commit()
    }

    func setCurrent(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        currentLayer.contents = image
        CATransaction.commit()
    }

    func setTranslation(_ translation: CGFloat,
                        animated: Bool,
                        duration: CFTimeInterval = 0.22,
                        completion: (() -> Void)? = nil) {
        let size = bounds.size
        let progress = size.width > 0.0 ? translation / size.width : 0.0
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1.0))
        } else {
            CATransaction.setDisableActions(true)
        }
        CATransaction.setCompletionBlock(completion)
        let pageRect = CGRect(origin: .zero, size: size)
        previousLayer.frame = pageRect.offsetBy(dx: (translation - size.width) * 0.3, dy: 0.0)
        dimLayer.frame = pageRect
        dimLayer.opacity = Float(0.12 * (1.0 - progress))
        currentLayer.frame = pageRect.offsetBy(dx: translation, dy: 0.0)
        currentLayer.shadowPath = CGPath(rect: pageRect, transform: nil)
        CATransaction.commit()
    }
}
