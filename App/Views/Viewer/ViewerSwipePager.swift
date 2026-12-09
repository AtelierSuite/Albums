import SwiftUI

struct ViewerSwipePager<Current: View, Neighbor: View>: View {

    var currentIndex: Int
    var hasPrevious: Bool
    var hasNext: Bool
    var isEnabled: Bool
    var hitInsets: EdgeInsets
    var navigate: (Int) -> Void
    @ViewBuilder var neighbor: (Int) -> Neighbor
    @ViewBuilder var current: () -> Current

    @State private var swipeOffset: CGFloat = 0.0
    @State private var swipeBase: CGFloat = 0.0
    @State private var isSwipeTracking: Bool = false
    @State private var swipeContentWidth: CGFloat = 0.0
    @State private var pendingSwipeTarget: Int?

    var body: some View {
        ZStack {
            if swipeOffset > 0.0, hasPrevious {
                neighbor(currentIndex - 1)
                    .offset(x: swipeOffset - swipeSlideDistance)
            }
            if swipeOffset < 0.0, hasNext {
                neighbor(currentIndex + 1)
                    .offset(x: swipeOffset + swipeSlideDistance)
            }
            current()
                .offset(x: swipeOffset)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            swipeContentWidth = newWidth
        }
        .contentShape(SwipeHitShape(insets: hitInsets))
        .gesture(HorizontalSwipeGesture(isEnabled: isEnabled,
                                        onChanged: trackSwipe) { translation, predicted, velocity in
            endSwipeTracking(translation: translation, predictedTranslation: predicted,
                             velocity: velocity)
        })
    }

    private var swipeSlideDistance: CGFloat {
        max(swipeContentWidth, 1.0) + 32.0
    }

    private func trackSwipe(translation: CGFloat) {
        guard isEnabled else { return }
        if !isSwipeTracking {
            finalizePendingSwipe()
            swipeBase = swipeOffset
            isSwipeTracking = true
        }
        var offset = swipeBase + translation
        if swipeBase == 0.0,
           (!hasPrevious && offset > 0.0) || (!hasNext && offset < 0.0) {
            offset /= 3.0
        }
        swipeOffset = offset
    }

    private func endSwipeTracking(translation: CGFloat, predictedTranslation: CGFloat, velocity: CGFloat) {
        guard isSwipeTracking else { return }
        isSwipeTracking = false
        endSwipe(predictedOffset: swipeOffset + (predictedTranslation - translation), velocity: velocity)
    }

    private func endSwipe(predictedOffset: CGFloat, velocity: CGFloat) {
        let threshold = swipeSlideDistance / 3.0
        if predictedOffset < -threshold, hasNext {
            commitSwipe(destination: -swipeSlideDistance, target: currentIndex + 1, velocity: velocity)
        } else if predictedOffset > threshold, hasPrevious {
            commitSwipe(destination: swipeSlideDistance, target: currentIndex - 1, velocity: velocity)
        } else {
            animateSwipe(to: 0.0, velocity: velocity)
        }
    }

    private func commitSwipe(destination: CGFloat, target: Int, velocity: CGFloat) {
        // The index swap is deferred to finalizePendingSwipe, which runs when this animation completes
        // or as soon as the next drag begins, so rapid swipes never act on a stale index.
        pendingSwipeTarget = target
        animateSwipe(to: destination, velocity: velocity) {
            finalizePendingSwipe()
        }
    }

    private func finalizePendingSwipe() {
        guard let target = pendingSwipeTarget else { return }
        pendingSwipeTarget = nil
        let advancing = target > currentIndex
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            navigate(target)
            swipeOffset += advancing ? swipeSlideDistance : -swipeSlideDistance
        }
    }

    private func animateSwipe(to destination: CGFloat, velocity: CGFloat, completion: (() -> Void)? = nil) {
        let distance = destination - swipeOffset
        // interpolatingSpring expects initialVelocity as a fraction of the remaining distance per second.
        let initialVelocity = abs(distance) > 0.1 ? velocity / distance : 0.0
        withAnimation(.interpolatingSpring(stiffness: 280.0, damping: 30.0,
                                           initialVelocity: initialVelocity)) {
            swipeOffset = destination
        } completion: {
            completion?()
        }
    }
}

private struct SwipeHitShape: Shape {

    var insets: EdgeInsets

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - insets.leading,
                    y: rect.minY - insets.top,
                    width: rect.width + insets.leading + insets.trailing,
                    height: rect.height + insets.top + insets.bottom))
    }
}
