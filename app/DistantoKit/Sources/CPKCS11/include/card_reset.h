#ifndef DISTANTO_CARD_RESET_H
#define DISTANTO_CARD_RESET_H

/// Whether a card's reply to a command means it no longer answers: every card replies at least with
/// a two byte status. `result` is what SCardTransmit returned.
int cg_card_is_mute(int result, unsigned long reply_length);

/// Asks every inserted card one harmless question (no PIN, nothing on the card changes) and resets
/// those that do not answer (warm reset). A card that answers is left alone, and so is one that cannot
/// even be connected to (it has to be inserted again). macOS only (elsewhere it does nothing).
/// @return how many cards were reset.
int cg_reset_mute_cards(void);

#endif
