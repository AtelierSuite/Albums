import Engine
import SwiftUI

protocol ViewerLayout: View {
    var isLandscape: Bool { get }
    var fitToScreen: Bool { get }
    var magnification: CGFloat { get }
}

extension ViewerLayout {

    var imageCornerRadius: CGFloat {
        fitToScreen ? 0.0 : 8.0
    }

    var imageShadowOpacity: CGFloat {
        fitToScreen ? 0.0 : 0.2
    }

    var imageInsets: EdgeInsets {
        guard !fitToScreen else { return EdgeInsets() }
        return EdgeInsets(top: isLandscape ? 4.0 : 20.0, leading: 0.0,
                          bottom: isLandscape ? 0.0 : 20.0, trailing: 0.0)
    }

    var swipeHitInsets: EdgeInsets {
        guard !fitToScreen else { return EdgeInsets() }
        if isLandscape {
            return EdgeInsets(top: 8.0, leading: 0.0, bottom: 8.0, trailing: 8.0)
        }
        return EdgeInsets(top: 20.0, leading: 20.0, bottom: 0.0, trailing: 20.0)
    }

    @ViewBuilder
    func viewerLayout<Content: View, Carousel: View>(
        showsCarousel: Bool, content: Content, @ViewBuilder carousel: (Axis) -> Carousel
    ) -> some View {
        if isLandscape {
            HStack(spacing: 0.0) {
                if showsCarousel {
                    carousel(.vertical)
                        .padding(.vertical, fitToScreen ? 0.0 : -8.0)
                        .hiddenWhileZoomed(magnification > 1.0, toward: .leading)
                }
                content
                    .zIndex(1)
            }
            .padding(fitToScreen ? 0.0 : 8.0)
            .padding(.leading, fitToScreen ? 0.0 : 40.0)
        } else {
            VStack(alignment: .center, spacing: 0.0) {
                content
                    .zIndex(1)

                if showsCarousel {
                    carousel(.horizontal)
                        .padding(.top, fitToScreen ? 12.0 : 0.0)
                        .padding(.horizontal, fitToScreen ? 0.0 : -20.0)
                        .hiddenWhileZoomed(magnification > 1.0, toward: .bottom)
                }
            }
            .padding([.top, .horizontal], fitToScreen ? 0.0 : 20.0)
            #if os(macOS)
            .padding(.bottom, 16.0)
            #endif
        }
    }
}

struct ViewerResolutionBadge: View {

    let image: PlatformImage

    var body: some View {
        HStack(alignment: .center, spacing: 2.0) {
            Text(verbatim: "\(Int(image.size.width * image.scale))")
            Text(verbatim: "×")
            Text(verbatim: "\(Int(image.size.height * image.scale))")
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar, in: .capsule)
        .padding(8)
        .transition(.opacity)
    }
}
