extension CardMonitor {
    /// After every event about the cards.
    func settle() {
        if awaitsFirstAnswer { awaitsFirstAnswer = platform.awaitsCertificates() }
        expectCertificates()
        stopOutdatedCheck()
    }

    /// A card was taken out of a reader: what was read through the module may be its, and a running check
    /// may wait for it. That check is stopped at once – the card may be back before the system reports
    /// it gone, or another one stay in another reader – and the cards still known are checked anew.
    func forgetCardTakenOut() {
        let wasChecking = isChecking
        forgetCertificatesFromModule()
        guard wasChecking else { return }
        checkTask?.cancel()
        // With the certificates from the check (Linux) the next one follows anyway (`cardsChanged`).
        guard platform.certificatesFromCheck == nil else { return }
        cardsGeneration += 1
        resetTried = false  // the check stopped may not have got to resetting a mute card
        scheduleCheck()
    }

    /// The cards were taken out while they were checked: the module may wait for them for a long time
    /// (ProID+ over 30 s), "checking" meanwhile without a card and keeping a card put in again waiting.
    /// With a card still in a reader the check ends by itself.
    private func stopOutdatedCheck() {
        guard !hasCard, checkGeneration != cardsGeneration else { return }
        checkTask?.cancel()
    }
}
