import Foundation

actor IGDBRateLimiter {
    private let maxRequests: Int
    private let window: TimeInterval
    private let now: @Sendable () -> TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private var timestamps: [TimeInterval] = []

    init(
        maxRequests: Int = 4,
        window: TimeInterval = 1.05,
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            guard seconds > 0 else { return }
            try await Task.sleep(for: .seconds(seconds))
        }
    ) {
        self.maxRequests = max(1, maxRequests)
        self.window = max(0.01, window)
        self.now = now
        self.sleep = sleep
    }

    func acquire() async throws {
        while true {
            try Task.checkCancellation()
            let current = now()
            let cutoff = current - window
            timestamps.removeAll { $0 <= cutoff }

            if timestamps.count < maxRequests {
                timestamps.append(current)
                return
            }

            guard let oldest = timestamps.first else {
                timestamps.append(current)
                return
            }
            let waitTime = max(0.001, (oldest + window) - current)
            try await sleep(waitTime)
        }
    }
}
