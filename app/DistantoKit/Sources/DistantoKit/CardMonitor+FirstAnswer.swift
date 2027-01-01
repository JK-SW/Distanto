extension CardMonitor {
    public var isReadingCard: Bool { reading.isReading || (awaitsFirstAnswer && certificates.isEmpty) }

    /// After the start: until the system says which certificates there are, a card is being read. Not for
    /// long: a system that does not answer says nothing about a card (none may be inserted).
    func awaitFirstAnswer() {
        guard platform.awaitsCertificates() else { return }
        awaitsFirstAnswer = true
        Task { [weak self] in
            try? await Task.sleep(for: CardReadingState.givesUpWithModuleAfter)
            self?.awaitsFirstAnswer = false
        }
    }
}
