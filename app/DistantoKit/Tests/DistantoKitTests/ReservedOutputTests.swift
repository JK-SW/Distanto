import Foundation
import Testing

@testable import DistantoKit

struct ReservedOutputTests {
    /// What anything else writes to the output after the reservation goes to the errors; only the
    /// answer reaches the original output (the PIN dialog's PIN, alone on its first line).
    @Test func onlyTheAnswerReachesTheOutput() throws {
        let output = Pipe()
        let errors = Pipe()
        // A copy of the pipe's write end stands in for the process's standard output.
        let standardOutput = dup(output.fileHandleForWriting.fileDescriptor)
        try #require(standardOutput >= 0)
        let answer = ReservedOutput.reserve(output: standardOutput, errors: errors.fileHandleForWriting.fileDescriptor)
        #expect(answer.fileDescriptor != standardOutput)
        #expect(fcntl(answer.fileDescriptor, F_GETFD) & FD_CLOEXEC != 0, "not inherited by the module's processes")

        _ = "debug: module loaded\n".withCString { write(standardOutput, $0, strlen($0)) }
        answer.write(Data("1234\n".utf8))
        close(standardOutput)
        close(answer.fileDescriptor)
        try output.fileHandleForWriting.close()
        try errors.fileHandleForWriting.close()

        #expect(output.fileHandleForReading.readDataToEndOfFile() == Data("1234\n".utf8))
        #expect(errors.fileHandleForReading.readDataToEndOfFile() == Data("debug: module loaded\n".utf8))
    }
}
