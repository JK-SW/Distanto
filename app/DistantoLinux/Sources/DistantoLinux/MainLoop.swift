internal import CAdw
import Foundation

// Swift's main actor runs on the main dispatch queue. GTK's loop (GLib) does not drain that queue
// by itself; libdispatch offers the hooks Foundation's RunLoop uses on Linux for this: a file
// descriptor that becomes readable when work is queued, and the call that runs the work.

@_silgen_name("_dispatch_get_main_queue_handle_4CF")
private func mainQueueHandle() -> Int32

@_silgen_name("_dispatch_main_queue_callback_4CF")
private func runMainQueue(_ message: UnsafeMutableRawPointer?)

enum MainLoop {
    /// Runs the main queue (main actor tasks, `Process` termination handlers hopping to it) from
    /// GLib's loop. Call once, before the application runs.
    static func attachMainQueue() {
        let source: GUnixFDSourceFunc = { descriptor, _, _ in
            // An eventfd: read, it is ready again only for new work. Left unread, the source would
            // run all the time and starve GTK's drawing and layout, which have a lower priority.
            var count: UInt64 = 0
            _ = read(descriptor, &count, MemoryLayout<UInt64>.size)
            runMainQueue(nil)
            return 1  // G_SOURCE_CONTINUE
        }
        g_unix_fd_add(mainQueueHandle(), G_IO_IN, source, nil)
    }
}
