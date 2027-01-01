import Foundation
import Testing

@testable import DistantoKit

/// The client's output is read to its end, also when it writes and exits at once.
struct OutputLinesTests {
    private func lines(of text: String) async throws -> [String] {
        let pipe = Pipe()
        let written = Data(text.utf8)
        let writer = Thread {
            try? pipe.fileHandleForWriting.write(contentsOf: written)
            try? pipe.fileHandleForWriting.close()
        }
        // What fits into the pipe is there with its end before anybody reads: one event for both.
        writer.start()
        if written.count < 4096 {
            while !writer.isFinished { try await Task.sleep(for: .milliseconds(1)) }
        }
        var lines: [String] = []
        for await line in pipe.fileHandleForReading.outputLines(onError: { _ in }) { lines.append(line) }
        return lines
    }

    @Test(.timeLimit(.minutes(1))) func theEndComesWithTheLastData() async throws {
        #expect(try await lines(of: "first line\nlast without an end") == ["first line", "last without an end"])
        #expect(try await lines(of: "only line\n") == ["only line"])
        #expect(try await lines(of: "").isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func moreThanOneReadTakes() async throws {
        let expected = (0..<20_000).map { "line number \($0)" }
        #expect(try await lines(of: expected.joined(separator: "\n")) == expected)
    }
}
