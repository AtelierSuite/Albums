import Engine
import SwiftUI

struct ViewerImmersiveBackground: View {

    @Environment(\.colorScheme) private var colorScheme

    var image: PlatformImage
    var orientationEdit: PicOrientationEdit = .identity

    var body: some View {
        Canvas { [edit = orientationEdit.normalized] context, size in
            context.addFilter(.blur(radius: 40))
            context.addFilter(.brightness(colorScheme == .dark ? -0.5 : 0.1))
            let imageSize = image.size
            let drawnSize = edit.swapsDimensions
                ? CGSize(width: imageSize.height, height: imageSize.width) : imageSize
            let scale = max(size.width / drawnSize.width, size.height / drawnSize.height)
            let drawWidth = imageSize.width * scale
            let drawHeight = imageSize.height * scale
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: edit.isMirrored ? -1.0 : 1.0, y: 1.0)
            context.rotate(by: .degrees(Double(edit.quarterTurns) * -90.0))
            context.draw(Image(platformImage: image),
                         in: CGRect(x: -drawWidth / 2, y: -drawHeight / 2, width: drawWidth, height: drawHeight))
        }
        .ignoresSafeArea()
    }
}
