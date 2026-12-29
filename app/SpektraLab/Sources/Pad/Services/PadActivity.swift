#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

/// Both print paths borrow the same idle timer. Backgrounding invalidates an
/// in-flight GPU job even if foregrounding happens before it returns.
@MainActor
final class PadActivity {
    static let shared = PadActivity()
    private var owners = Set<UUID>()
    private var original = false
    private var suspended = UIApplication.shared.applicationState == .background
    private var generation = 0
    private var running: [UUID: Task<Void,Error>] = [:]

    func begin() -> UUID {
        if owners.isEmpty { original = UIApplication.shared.isIdleTimerDisabled }
        let id = UUID()
        owners.insert(id)
        update()
        return id
    }
    func end(_ token: UUID) {
        guard owners.remove(token) != nil else { return }
        update()
    }
    private func update() {
        UIApplication.shared.isIdleTimerDisabled = owners.isEmpty || suspended ? original : true
    }
    func scene(_ phase: ScenePhase) {
        switch phase {
        case .background:
            suspended = true
            generation += 1
            for task in running.values { task.cancel() }
        case .active: suspended = false
        default: return
        }
        if !owners.isEmpty { update() }
    }

    func ready() async throws {
        while suspended { try await Task.sleep(for:.milliseconds(150)) }
        try Task.checkCancellation()
    }

    /// The caller commits by atomic rename after its final cancellation check.
    /// No side effect following that rename may throw CancellationError.
    func foreground(_ work: @escaping @MainActor () async throws -> Void) async throws {
        while true {
            try await ready()
            let id = UUID(), start = generation
            let job = Task { @MainActor in
                try Task.checkCancellation()
                try await work()
            }
            running[id] = job
            defer { running[id] = nil }
            do {
                try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                return
            } catch {
                try Task.checkCancellation()
                if start == generation { throw error }
            }
        }
    }
}
#endif
