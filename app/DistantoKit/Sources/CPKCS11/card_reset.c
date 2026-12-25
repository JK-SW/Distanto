#include "card_reset.h"

#ifdef __APPLE__

#include <PCSC/winscard.h>
#include <PCSC/wintypes.h>
#include <string.h>

#define MAX_READERS_LENGTH 4096
#define MAX_REPLY_LENGTH 258

int cg_card_is_mute(int result, unsigned long reply_length)
{
	if (result == (int)SCARD_W_UNRESPONSIVE_CARD || result == (int)SCARD_E_NOT_TRANSACTED)
		return 1;
	return result == (int)SCARD_S_SUCCESS && reply_length < 2;
}

/// Shares the card (never waits for exclusive use) and resets it if it is mute. Returns 1 if it did.
static int reset_if_mute(SCARDCONTEXT context, const char* reader)
{
	SCARDHANDLE card = 0;
	uint32_t protocol = 0;
	const uint32_t protocols = SCARD_PROTOCOL_T0 | SCARD_PROTOCOL_T1;
	if (SCardConnect(context, reader, SCARD_SHARE_SHARED, protocols, &card, &protocol) != SCARD_S_SUCCESS)
		return 0;
	/* GET CHALLENGE: unlike SELECT it does not change what is selected on the card. */
	const unsigned char question[] = { 0x00, 0x84, 0x00, 0x00, 0x08 };
	unsigned char reply[MAX_REPLY_LENGTH];
	uint32_t length = sizeof(reply);
	const SCARD_IO_REQUEST* header = protocol == SCARD_PROTOCOL_T0 ? SCARD_PCI_T0 : SCARD_PCI_T1;
	const int result = (int)SCardTransmit(card, header, question, sizeof(question), NULL, reply, &length);
	int done = 0;
	if (cg_card_is_mute(result, length))
		done = SCardReconnect(card, SCARD_SHARE_SHARED, protocols, SCARD_RESET_CARD, &protocol) == SCARD_S_SUCCESS;
	(void)SCardDisconnect(card, SCARD_LEAVE_CARD);
	return done;
}

int cg_reset_mute_cards(void)
{
	SCARDCONTEXT context = 0;
	if (SCardEstablishContext(SCARD_SCOPE_SYSTEM, NULL, NULL, &context) != SCARD_S_SUCCESS)
		return 0;
	/* Two bytes stay zero: the list always ends, whatever the service wrote. */
	char readers[MAX_READERS_LENGTH + 2];
	memset(readers, 0, sizeof(readers));
	uint32_t length = MAX_READERS_LENGTH;
	int count = 0;
	if (SCardListReaders(context, NULL, readers, &length) == SCARD_S_SUCCESS)
	{
		for (const char* reader = readers; *reader; reader += strlen(reader) + 1)
			count += reset_if_mute(context, reader);
	}
	(void)SCardReleaseContext(context);
	return count;
}

#else

int cg_card_is_mute(int result, unsigned long reply_length)
{
	return result == 0 && reply_length < 2;
}

int cg_reset_mute_cards(void)
{
	return 0;
}

#endif
