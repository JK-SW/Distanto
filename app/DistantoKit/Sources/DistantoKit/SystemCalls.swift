#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#else
    #error("Unsupported C library: add it to SystemCalls.swift")
#endif

// System calls whose names clash with methods (`FileHandle.read`, `ProcessGroup.kill`), so they are
// called through the C library module: Darwin on Apple platforms, Glibc or Musl on Linux.

func systemRead(_ descriptor: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
    #if canImport(Darwin)
        Darwin.read(descriptor, buffer, count)
    #elseif canImport(Glibc)
        Glibc.read(descriptor, buffer, count)
    #else
        Musl.read(descriptor, buffer, count)
    #endif
}

func systemKill(_ pid: pid_t, _ signal: Int32) -> Int32 {
    #if canImport(Darwin)
        Darwin.kill(pid, signal)
    #elseif canImport(Glibc)
        Glibc.kill(pid, signal)
    #else
        Musl.kill(pid, signal)
    #endif
}

/// Ends a process that did not quit when asked (`SIGKILL`).
func systemForceKill(_ pid: pid_t) -> Int32 {
    systemKill(pid, SIGKILL)
}

func systemSend(_ socket: Int32, _ buffer: UnsafeRawPointer?, _ count: Int, _ flags: Int32) -> Int {
    #if canImport(Darwin)
        Darwin.send(socket, buffer, count, flags)
    #elseif canImport(Glibc)
        Glibc.send(socket, buffer, count, flags)
    #else
        Musl.send(socket, buffer, count, flags)
    #endif
}
