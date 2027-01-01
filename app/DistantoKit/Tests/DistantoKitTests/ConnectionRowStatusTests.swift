import Testing

@testable import DistantoKit

struct ConnectionRowStatusTests {
    @Test func showsEveryStateAsAnIcon() {
        #expect(ConnectionRowStatus.connecting.mark == .progress && ConnectionRowStatus.stopping.mark == .progress)
        // What waits for the user or for another connection is not in progress.
        #expect(ConnectionRowStatus.pin.mark == .key && ConnectionRowStatus.waiting.mark == .clock)
        #expect(ConnectionRowStatus.connected.mark == .checkmark)
        #expect(ConnectionRowStatus.reconnecting.mark == .arrows && ConnectionRowStatus.failed.mark == .warning)
    }

    @Test func showsNothingBeforeAndAfterAConnection() {
        func status(_ phase: SessionPhase?) -> ConnectionRowStatus? {
            ConnectionRowStatus(phase: phase, stopping: false, waiting: false, preparing: false)
        }
        #expect(status(nil) == nil && status(.ended(.closedByUser)) == nil)
        #expect(status(.waitingForPIN) == .pin)
    }
}
