extension CardMonitor {
    /// While a connection runs, the card is not reset nor checked again on its own (the remote computer
    /// uses it). A check that did not find it ready then, e.g. just after waking up, must not keep other
    /// connections from starting until that one ends: it is repeated when the user may want one.
    public func checkAgainDuringConnection() {
        guard !mayReset(), !isCheckPending, ![nil, .ready].contains(pkcs11State) else { return }
        scheduleCheck()
    }
}
