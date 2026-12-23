import ActivityCore
import Foundation
import Observation

/// Steers snapshot and film runs (see SnapshotRunner); does nothing in normal use.
@MainActor @Observable
final class DemoDriver {
    static let shared = DemoDriver()
    /// Position of the Overview's crosshair, 0…1 (ACTIVITYPLUS_POINTER).
    var pointer: Double?
    /// Holds the readings still while frames are taken.
    @ObservationIgnored var frozen = false
    /// Apps left out of public screenshots, comma separated (ACTIVITYPLUS_HIDE_APPS).
    @ObservationIgnored private var hidden: Set<String> = []

    private init() {
        guard SnapshotRunner.isActive else { return }
        let environment = ProcessInfo.processInfo.environment
        pointer = environment["ACTIVITYPLUS_POINTER"].flatMap(Double.init)
        hidden = Set((environment["ACTIVITYPLUS_HIDE_APPS"] ?? "").lowercased().split(separator: ",").map(String.init))
    }

    func filter(_ snapshot: SystemSnapshot) -> SystemSnapshot {
        guard !hidden.isEmpty else { return snapshot }
        var result = snapshot
        result.apps.removeAll { hidden.contains($0.name.lowercased()) }
        return result
    }
}
