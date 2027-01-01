import Foundation
import Synchronization
import Testing

@testable import DistantoKit

@MainActor
struct SystemCertificatesTests {
    /// The system: answers one question each time it is allowed to.
    final class FakeSystem: Sendable {
        let answers = Mutex<[CardCertificate]>([])
        let questions = Mutex(0)
        let mayAnswer = DispatchSemaphore(value: 0)

        func read() -> [CardCertificate] {
            questions.withLock { $0 += 1 }
            let listed = answers.withLock(\.self)
            mayAnswer.wait()
            return listed
        }
    }

    let system = FakeSystem()
    let first = CardCertificate(tokenID: "first", holderName: "A", sha1: "aa", extendedKeyUsages: [])
    let second = CardCertificate(tokenID: "second", holderName: "B", sha1: "bb", extendedKeyUsages: [])

    private func wait(until condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func doesNotWaitForASystemThatDoesNotAnswer() async {
        let certificates = SystemCertificates(read: system.read)
        var changes = 0
        certificates.onChange = { changes += 1 }
        system.answers.withLock { $0 = [first] }
        certificates.refresh()
        #expect(certificates.certificates.isEmpty && changes == 0)
        system.mayAnswer.signal()
        await wait { changes == 1 }
        #expect(certificates.certificates == [first])
    }

    @Test func asksAgainWhenTheCardsChangedMeanwhile() async {
        let certificates = SystemCertificates(read: system.read)
        var changes = 0
        certificates.onChange = { changes += 1 }
        system.answers.withLock { $0 = [first] }
        certificates.refresh()
        await wait { system.questions.withLock(\.self) == 1 }
        // Two changes while the system does not answer: one more question, the old answer is not used.
        system.answers.withLock { $0 = [second] }
        certificates.refresh()
        certificates.refresh()
        system.mayAnswer.signal()
        await wait { system.questions.withLock(\.self) == 2 }
        #expect(certificates.certificates.isEmpty && changes == 0)
        system.mayAnswer.signal()
        await wait { changes == 1 }
        #expect(certificates.certificates == [second] && system.questions.withLock(\.self) == 2)
    }

    @Test func forgetsARemovedTokenAtOnce() async {
        let certificates = SystemCertificates(read: system.read)
        var changes = 0
        certificates.onChange = { changes += 1 }
        system.answers.withLock { $0 = [first, second] }
        certificates.refresh()
        system.mayAnswer.signal()
        await wait { changes == 1 }
        system.answers.withLock { $0 = [second] }
        certificates.tokenRemoved("first")
        #expect(certificates.certificates == [second] && changes == 2)
        system.mayAnswer.signal()
        await wait { changes == 3 }
        #expect(certificates.certificates == [second])
    }

    /// Waking up is told with the cards now, not with those before sleeping.
    @Test func tellsWhoAsksOnceTheSystemAnswered() async {
        let certificates = SystemCertificates(read: system.read)
        var (changes, woken) = (0, [[CardCertificate]]())
        certificates.onChange = { changes += 1 }
        system.answers.withLock { $0 = [second] }
        certificates.refresh(within: .seconds(60)) { woken.append(certificates.certificates) }
        #expect(woken.isEmpty && !certificates.hasAnswered)
        system.mayAnswer.signal()
        await wait { !woken.isEmpty }
        #expect(woken == [[second]] && changes == 0 && certificates.hasAnswered)
    }

    @Test func tellsWhoAsksAlsoWithoutAnAnswer() async {
        let certificates = SystemCertificates(read: system.read)
        var (changes, woken) = (0, 0)
        certificates.onChange = { changes += 1 }
        certificates.refresh(within: .milliseconds(50)) { woken += 1 }
        await wait { woken == 1 }
        #expect(changes == 0 && !certificates.hasAnswered)
        // The late answer is a change of its own.
        system.mayAnswer.signal()
        await wait { changes == 1 }
        #expect(woken == 1)
    }
}
