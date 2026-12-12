import Foundation
@preconcurrency import SQLite

extension DataActor {
    public func picSkeletons(withIDs ids: [String]) throws -> [Pic] {
        guard !ids.isEmpty else { return [] }
        let query = picsTable
            .filter(ids.contains(picId) && picDateDeleted == nil)
            .select(picSkeletonColumns)
        let fetched = try database.safeRows(query).map { picFrom(row: $0) }
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }
}
