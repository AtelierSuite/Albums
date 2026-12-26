import Foundation
import Photos

struct PHObjectWrapper<Object: PHObject>: Hashable {
    let object: Object

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.object.localIdentifier == rhs.object.localIdentifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(object.localIdentifier)
    }
}
