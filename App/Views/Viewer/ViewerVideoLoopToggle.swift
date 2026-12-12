import SwiftUI

struct ViewerVideoLoopToggle: View {
    @AppStorage(viewerLoopVideosKey,
                store: UserDefaults(suiteName: "group.com.tsubuzaki.IllustMate"))
    private var isLooping: Bool = false

    var body: some View {
        Toggle("Shared.Loop", systemImage: "repeat", isOn: $isLooping)
    }
}
