import Foundation
import Testing

@testable import DistantoKit

extension FreeRDPCommandTests {
    /// Core Audio on macOS; on Linux no output named, so the client connects without sound when
    /// PulseAudio cannot be opened.
    @Test func soundGoesToTheSystemsOutput() {
        #if os(macOS)
            #expect(FreeRDPCommand.soundArgument == "/sound:sys:mac")
        #else
            #expect(FreeRDPCommand.soundArgument == "/sound")
        #endif
    }
}

extension FreeRDPCommandTests {
    /// On Linux the remote desktop's window belongs to Distanto (one icon in the panel).
    @Test func desktopWindowBelongsToDistanto() throws {
        let arguments = try command(profile()).arguments
        #if os(Linux)
            #expect(arguments.contains("/wm-class:io.github.jk_sw.Distanto"))
        #else
            #expect(!arguments.contains { $0.hasPrefix("/wm-class") })
        #endif
    }
}
