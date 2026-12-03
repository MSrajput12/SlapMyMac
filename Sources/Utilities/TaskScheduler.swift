import Foundation

/// A cancellable delayed action on the main actor.
@MainActor
public final class TaskScheduler: Scheduling {
    private final class Handle: ScheduledTask {
        private let task: Task<Void, Never>
        init(_ task: Task<Void, Never>) { self.task = task }
        func cancel() { task.cancel() }
    }

    public init() {}

    public func schedule(after seconds: TimeInterval,
                         _ work: @escaping @MainActor () -> Void) -> ScheduledTask {
        let task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            work()
        }
        return Handle(task)
    }
}
