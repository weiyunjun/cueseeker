import CueSeekerCore
import Foundation

@MainActor
public enum ExcerptOpenPerformanceTracker {
    private struct PendingSession {
        let listID: Int64
        let title: String
        let startedAt: UInt64
        var dataReadyAt: UInt64?
        var count: Int?
        var cacheHit: Bool?
    }

    private static var pendingSessionsByListID: [Int64: PendingSession] = [:]

    public static func beginOpen(listID: Int64, title: String) {
        pendingSessionsByListID[listID] = PendingSession(
            listID: listID,
            title: title,
            startedAt: DispatchTime.now().uptimeNanoseconds
        )
    }

    public static func recordDataReady(
        listID: Int64,
        count: Int,
        cacheHit: Bool
    ) {
        guard var session = pendingSessionsByListID[listID] else {
            return
        }

        let now = DispatchTime.now().uptimeNanoseconds
        session.dataReadyAt = now
        session.count = count
        session.cacheHit = cacheHit

        if count == 0 {
            let totalDuration = Double(now - session.startedAt) / 1_000_000
            emit(
                listID: session.listID,
                title: session.title,
                count: 0,
                totalDuration: totalDuration,
                dataReadyDuration: totalDuration,
                viewRenderDuration: 0.0,
                cacheHit: cacheHit
            )
            pendingSessionsByListID.removeValue(forKey: listID)
            return
        }

        pendingSessionsByListID[listID] = session
    }

    public static func recordVisibleRowsRendered(
        listID: Int64? = nil,
        visibleRows: Range<Int>
    ) {
        guard !visibleRows.isEmpty else {
            return
        }
        let resolvedListID = listID ?? (pendingSessionsByListID.count == 1 ? pendingSessionsByListID.keys.first : nil)
        guard let resolvedListID,
              let session = pendingSessionsByListID[resolvedListID],
              let dataReadyAt = session.dataReadyAt,
              let count = session.count,
              let cacheHit = session.cacheHit
        else {
            return
        }
        pendingSessionsByListID.removeValue(forKey: resolvedListID)

        let now = DispatchTime.now().uptimeNanoseconds
        let totalDuration = Double(now - session.startedAt) / 1_000_000
        let dataReadyDuration = Double(dataReadyAt - session.startedAt) / 1_000_000
        let viewRenderDuration = Double(now - dataReadyAt) / 1_000_000

        emit(
            listID: session.listID,
            title: session.title,
            count: count,
            totalDuration: totalDuration,
            dataReadyDuration: dataReadyDuration,
            viewRenderDuration: viewRenderDuration,
            cacheHit: cacheHit
        )
    }

    public static func cancelOpen(listID: Int64? = nil) {
        if let listID {
            pendingSessionsByListID.removeValue(forKey: listID)
        } else {
            pendingSessionsByListID.removeAll()
        }
    }

    private static func emit(
        listID: Int64,
        title: String,
        count: Int,
        totalDuration: Double,
        dataReadyDuration: Double,
        viewRenderDuration: Double,
        cacheHit: Bool
    ) {
        AppLogger.shared.info(
            .excerpt,
            "Excerpt list opened",
            fields: [
                ("list_id", "\(listID)"),
                ("title", title),
                ("count", "\(count)"),
                ("total_ms", String(format: "%.1f", totalDuration)),
                ("data_ms", String(format: "%.1f", dataReadyDuration)),
                ("render_ms", String(format: "%.1f", viewRenderDuration)),
                ("cache_hit", "\(cacheHit)")
            ]
        )
    }
}
