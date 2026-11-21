import BMAP
import BoseTransport

/// Runs async operations one at a time per key, in submission order.
actor KeyedSerializer {
    private var tails: [FunctionAddress: Task<Void, Never>] = [:]

    func run<T: Sendable>(_ key: FunctionAddress,
                          _ operation: @escaping @Sendable () async throws(TransportError) -> T)
        async throws(TransportError) -> T {
        let previous = tails[key]
        let task = Task<Result<T, TransportError>, Never> {
            await previous?.value
            do throws(TransportError) {
                return .success(try await operation())
            } catch {
                return .failure(error)
            }
        }
        tails[key] = Task { _ = await task.value }
        return try await task.value.get()
    }
}
