#if canImport(ObjectiveC)
    import Foundation
    import Testing

    @testable import DistantoKit

    struct KeptObservationTests {
        final class Slot: NSObject {
            @objc dynamic var state = 1
        }
        final class Reported: @unchecked Sendable {
            var states: [Int] = []
        }

        /// Nobody else keeps the object, as a reader's slot: its changes are still reported.
        @Test func theObjectStaysWhileObserved() {
            let reported = Reported()
            weak var slot: Slot?
            var kept: KeptObservation<Slot>?
            autoreleasepool {
                let created = Slot()
                slot = created
                kept = KeptObservation(of: created) {
                    $0.observe(\.state, options: [.initial]) { slot, _ in reported.states.append(slot.state) }
                }
            }
            slot?.state = 2
            #expect(reported.states == [1, 2] && kept != nil)
            kept = nil
            #expect(slot == nil, "released with the observation")
        }
    }
#endif
