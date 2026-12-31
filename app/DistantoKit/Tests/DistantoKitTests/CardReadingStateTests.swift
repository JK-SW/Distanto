import Dispatch
import Testing

@testable import DistantoKit

struct CardReadingStateTests {
    @Test func readsFromInsertionUntilCertificatesArrive() {
        var state = CardReadingState()
        let started = state.cardInReader(true, hasCertificates: false)
        #expect(started)
        #expect(state.isReading)
        state.certificatesChanged(found: true)
        #expect(!state.isReading)
    }

    /// At start the card is already known: nothing to read.
    @Test func knownCardIsNotRead() {
        var state = CardReadingState()
        let started = state.cardInReader(true, hasCertificates: true)
        #expect(!started)
        #expect(!state.isReading)
    }

    @Test func removalOrGivingUpEndsReading() {
        var removed = CardReadingState()
        _ = removed.cardInReader(true, hasCertificates: false)
        _ = removed.cardInReader(false, hasCertificates: false)
        #expect(!removed.isReading)

        var slow = CardReadingState()
        _ = slow.cardInReader(true, hasCertificates: false)
        slow.certificatesChanged(found: false)
        #expect(slow.isReading)
        slow.gaveUp()
        #expect(!slow.isReading)
    }
}

/// How long the certificates are awaited from the system.
@MainActor
struct CertificateWaitTests {
    /// The time waited when the system starts (and stops) to list certificates without handing them out.
    private func waited(limit: Int = 20, withheld: @escaping (Duration) -> Bool) async -> Duration {
        var time: Duration = .zero
        await CertificateWait(limit: .seconds(limit), sleep: { time += $0 }).run { withheld(time) }
        return time
    }

    @Test func waitsToTheLimitWhenNothingIsListed() async {
        #expect(await waited { _ in false } == .seconds(20))
        #expect(await waited(limit: 2) { _ in false } == .seconds(2))
    }

    @Test func waitsAMomentWhenListedAtOnce() async {
        #expect(await waited { _ in true } == .seconds(3))
    }

    /// Seen with ProID+: listed only seconds after the card was found in the reader.
    @Test func noticesCertificatesListedLater() async {
        #expect(await waited { $0 >= .seconds(5) } == .seconds(9))
    }

    /// Listed for a moment only: the system may still hand them out.
    @Test func listedForAMomentIsNotWithheld() async {
        #expect(await waited { $0 == .seconds(3) } == .seconds(20))
    }

    @Test func endsWhenCancelled() async {
        var asked = 0
        await CertificateWait(limit: .seconds(20), sleep: { _ in throw CancellationError() }).run {
            asked += 1
            return true
        }
        #expect(asked == 1)
    }
}

struct CardReadingLimitTests {
    @Test func theModuleReadsSoonerThanWaitingWithoutIt() {
        #expect(CardReadingState.givesUpAfter(checkTimeout: nil, moduleReads: false) == .seconds(20))
        #expect(CardReadingState.givesUpAfter(checkTimeout: nil, moduleReads: true) == .seconds(10))
        #expect(CardReadingState.givesUpAfter(checkTimeout: .seconds(15), moduleReads: false) == .seconds(20))
    }
}

/// Asking the system without waiting for an answer that does not come.
struct BlockingQuestionTests {
    @Test func answers() async {
        let question = BlockingQuestion()
        #expect(await question.ask { true } == true)
        #expect(await question.ask { false } == false)
    }

    @Test func isNotAskedAgainWhileItBlocks() async {
        let question = BlockingQuestion()
        let release = DispatchSemaphore(value: 0)
        let blocked = await question.ask(timeout: .milliseconds(50)) {
            release.wait()
            return true
        }
        #expect(blocked == nil)
        #expect(
            await question.ask {
                Issue.record("asked while the last question is open")
                return true
            } == nil)

        release.signal()
        // Answered late: it can be asked again.
        var answer: Bool?
        for _ in 0..<200 where answer == nil {
            try? await Task.sleep(for: .milliseconds(10))
            answer = await question.ask { true }
        }
        #expect(answer == true)
    }

    /// The wait for the certificates ends although the system never answers.
    @MainActor @Test func aBlockedSystemDoesNotProlongTheWait() async {
        let question = BlockingQuestion()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        var time: Duration = .zero
        await CertificateWait(limit: .seconds(20), sleep: { time += $0 }).run {
            await question.ask(timeout: .milliseconds(20)) {
                release.wait()
                return true
            } ?? false
        }
        #expect(time == .seconds(20))
    }
}
