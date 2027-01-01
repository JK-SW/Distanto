/* A PIN the card accepted before is not offered again once it may be wrong (patch 0039),
 * and a card away for a moment is opened once more before the PIN is used (patch 0043). The client's
 * source is included, so its internal login can be called; the PKCS#11 module is a fake below. Each
 * step runs in a process of its own, as the clients of several connections do. */
#include <unistd.h>
#include <winpr/synch.h>
/* The wait for the lock in a hundredth of the time. */
#define Sleep(milliseconds) usleep((milliseconds) * 10)
#include "rdg_sc.c"

#include <stdio.h>
#include <sys/wait.h>

static CK_RV login_result;
static CK_FLAGS token_flags;
static const char* serial = "card 1";
static unsigned logins;

static CK_RV fake_login(CK_SESSION_HANDLE session, CK_USER_TYPE user, CK_UTF8CHAR* pin, CK_ULONG length)
{
	(void)session, (void)user, (void)pin, (void)length;
	logins++;
	return login_result;
}

static CK_RV fake_token_info(CK_SLOT_ID slot, CK_TOKEN_INFO* info)
{
	(void)slot;
	memset(info, 0, sizeof(*info));
	if (!serial)
		return CKR_TOKEN_NOT_PRESENT;
	memcpy(info->serialNumber, serial, strlen(serial));
	info->flags = token_flags;
	return CKR_OK;
}

static CK_RV open_results[2];
static unsigned opens, starts, stops;

static CK_RV fake_open(CK_SLOT_ID slot, CK_FLAGS flags, void* application, CK_NOTIFY notify,
                       CK_SESSION_HANDLE* session)
{
	(void)slot, (void)flags, (void)application, (void)notify;
	*session = 5;
	return opens < 2 ? open_results[opens++] : CKR_GENERAL_ERROR;
}

static CK_RV fake_start(void* arguments)
{
	(void)arguments;
	starts++;
	return CKR_OK;
}

static CK_RV fake_stop(void* reserved)
{
	(void)reserved;
	stops++;
	return CKR_OK;
}

static CK_FUNCTION_LIST functions = { .C_Login = fake_login,
	                                  .C_GetTokenInfo = fake_token_info,
	                                  .C_OpenSession = fake_open,
	                                  .C_Initialize = fake_start,
	                                  .C_Finalize = fake_stop };

/* Signs in; whether that used the PIN and whether it may be tried again are checked too. */
static BOOL signs_in(CK_RV result, CK_FLAGS flags, unsigned uses)
{
	rdgSc sc = { .p11 = &functions };
	const unsigned before = logins;
	login_result = result;
	token_flags = flags;
	const BOOL ok = sc_login(&sc, 7, "0000");
	if (logins - before != uses)
	{
		fprintf(stderr, "the PIN was offered %u times, not %u\n", logins - before, uses);
		_exit(2);
	}
	return ok;
}

#define CHECK(condition) \
	do \
	{ \
		if (!(condition)) \
		{ \
			fprintf(stderr, "line %d: %s\n", __LINE__, #condition); \
			_exit(1); \
		} \
	} while (0)

/* Two connections are open, then the PIN is changed: the first one costs an attempt, no other does. */
static void changed_pin(void)
{
	int ready[2], go[2];
	CHECK(pipe(ready) == 0 && pipe(go) == 0);
	const pid_t other = fork();
	CHECK(other >= 0);
	char byte = 0;
	if (other == 0)
	{
		CHECK(signs_in(CKR_OK, 0, 1));
		CHECK(write(ready[1], "r", 1) == 1 && read(go[0], &byte, 1) == 1);
		CHECK(!signs_in(CKR_PIN_INCORRECT, 0, 0));
		CHECK(rdg_sc_pin_rejected());
		_exit(0);
	}
	CHECK(signs_in(CKR_OK, 0, 1));
	CHECK(read(ready[0], &byte, 1) == 1);
	CHECK(signs_in(CKR_OK, 0, 1)); /* reconnected */
	CHECK(!signs_in(CKR_PIN_INCORRECT, 0, 1));
	CHECK(rdg_sc_pin_rejected() && !signs_in(CKR_OK, 0, 0));
	CHECK(write(go[1], "g", 1) == 1);
	int status = 0;
	CHECK(waitpid(other, &status, 0) == other && WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

/* A connection opened after that has the new PIN and reconnects with it. */
static void new_connection(void)
{
	CHECK(signs_in(CKR_OK, 0, 1));
	CHECK(signs_in(CKR_OK, 0, 1));
}

/* A typing mistake in a new connection does not stop the others. */
static void mistyped_pin(void)
{
	size_t before = 0, after = 0;
	int fd = -1;
	CHECK(sc_guard_lock(&fd) == SC_GUARD_LOCKED && sc_guard_count(fd, &before));
	close(fd);
	CHECK(!signs_in(CKR_PIN_INCORRECT, 0, 1));
	CHECK(sc_guard_lock(&fd) == SC_GUARD_LOCKED && sc_guard_count(fd, &after));
	close(fd);
	CHECK(before == after);
}

/* Another connection, with the card given, offers a PIN that was changed meanwhile. */
static void refused_elsewhere(const char* card)
{
	const pid_t other = fork();
	CHECK(other >= 0);
	if (other == 0)
	{
		g_pinAccepted = FALSE; /* a client of its own, not a copy of this one */
		g_tokenFlagsKnown = FALSE;
		serial = card;
		CHECK(signs_in(CKR_OK, 0, 1));
		serial = card ? card : "card 1";
		CHECK(!signs_in(CKR_PIN_INCORRECT, 0, 1));
		_exit(0);
	}
	int status = 0;
	CHECK(waitpid(other, &status, 0) == other && WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

/* A PIN another card refused says nothing about this one; the same card's does. */
static void two_cards(void)
{
	CHECK(signs_in(CKR_OK, 0, 1));
	for (int i = 0; i < 10; i++) /* more than is read at once */
		refused_elsewhere("card 2");
	CHECK(signs_in(CKR_OK, 0, 1));
	refused_elsewhere("card 1");
	CHECK(!signs_in(CKR_OK, 0, 0));
	CHECK(rdg_sc_pin_rejected());
}

/* A refusal by a card that could not be told counts for every card. */
static void unknown_card(void)
{
	CHECK(signs_in(CKR_OK, 0, 1));
	refused_elsewhere(NULL);
	CHECK(!signs_in(CKR_OK, 0, 0));
}

/* So does any refusal for a connection that does not know its card. */
static void unknown_own_card(void)
{
	serial = NULL;
	CHECK(signs_in(CKR_OK, 0, 1));
	refused_elsewhere("card 2");
	serial = "card 1";
	CHECK(!signs_in(CKR_OK, 0, 0));
}

/* A line that was not written whole counts for every card and leaves the next one readable. */
static void unfinished_line(void)
{
	int fd = -1;
	CHECK(signs_in(CKR_OK, 0, 1));
	const size_t before = g_guardCount;
	size_t after = 0;
	CHECK(sc_guard_lock(&fd) == SC_GUARD_LOCKED && write(fd, "\n12ab", 5) == 5);
	CHECK(sc_guard_count(fd, &after) && after == before + 1);
	CHECK(sc_guard_add(fd) && sc_guard_count(fd, &after) && after == before + 2);
	close(fd);
}

/* Another connection holds the lock for too long while this one signs in for the first time: it
 * reconnects later all the same, unless a PIN was refused since. */
static void busy_lock(void)
{
	int fd = -1;
	CHECK(sc_guard_lock(&fd) == SC_GUARD_LOCKED);
	CHECK(signs_in(CKR_OK, 0, 1));
	CHECK(!signs_in(CKR_OK, 0, 0)); /* still busy: later */
	CHECK(!rdg_sc_pin_rejected());
	close(fd);
	CHECK(signs_in(CKR_OK, 0, 1));
	refused_elsewhere("card 1");
	CHECK(!signs_in(CKR_OK, 0, 0));
}

static void wrong_pins_on_the_card(void)
{
	CHECK(signs_in(CKR_OK, 0, 1));
	CHECK(!signs_in(CKR_OK, CKF_USER_PIN_COUNT_LOW, 0));
	CHECK(rdg_sc_pin_rejected());
}

/* A module that reports the flag all the time, and a card that was away for a while. */
static void harmless(void)
{
	CHECK(signs_in(CKR_OK, CKF_USER_PIN_COUNT_LOW, 1));
	CHECK(signs_in(CKR_OK, CKF_USER_PIN_COUNT_LOW, 1));
	CHECK(!signs_in(CKR_TOKEN_NOT_PRESENT, CKF_USER_PIN_COUNT_LOW, 1));
	CHECK(!rdg_sc_pin_rejected());
	CHECK(signs_in(CKR_OK, CKF_USER_PIN_COUNT_LOW, 1));
	CHECK(!signs_in(CKR_OK, CKF_USER_PIN_COUNT_LOW | CKF_USER_PIN_FINAL_TRY, 0));
}

/* Without a usable file: a typed PIN is offered, a kept one is not. */
static void unusable_guard(void)
{
	CHECK(setenv("FREERDP_PIN_GUARD", "/nonexistent/pin-guard", 1) == 0);
	CHECK(signs_in(CKR_OK, 0, 1));
	CHECK(!signs_in(CKR_OK, 0, 0));
}

static void no_guard(void)
{
	CHECK(unsetenv("FREERDP_PIN_GUARD") == 0);
	CHECK(signs_in(CKR_OK, 0, 1));
	CHECK(signs_in(CKR_OK, 0, 1));
}

static BOOL opens_card(CK_RV first, CK_RV second, BOOL own_module)
{
	rdgSc sc = { .p11 = &functions, .weInitialized = own_module };
	open_results[0] = first;
	open_results[1] = second;
	opens = starts = stops = 0;
	const BOOL ok = sc_open_session(&sc, 7);
	CHECK(sc.weInitialized == own_module && starts == stops);
	return ok;
}

/* A card that seems to be away is tried once more with the module started again, unless another part
 * of the client started it; never with the PIN. */
static void card_away_for_a_moment(void)
{
	const CK_RV passing[] = { CKR_TOKEN_NOT_PRESENT, CKR_DEVICE_ERROR, CKR_DEVICE_REMOVED,
		                      CKR_TOKEN_NOT_RECOGNIZED };
	for (size_t i = 0; i < sizeof(passing) / sizeof(passing[0]); i++)
	{
		CHECK(opens_card(passing[i], CKR_OK, TRUE) && opens == 2 && starts == 1);
		CHECK(opens_card(passing[i], CKR_OK, FALSE) && opens == 2 && starts == 0);
		CHECK(!opens_card(passing[i], passing[i], TRUE) && opens == 2);
	}
	CHECK(opens_card(CKR_OK, CKR_OK, TRUE) && opens == 1 && starts == 0);
	CHECK(!opens_card(CKR_SLOT_ID_INVALID, CKR_OK, TRUE) && opens == 1);
	CHECK(logins == 0);
}

int main(void)
{
	void (*const steps[])(void) = { changed_pin,  new_connection,   mistyped_pin,    two_cards,
		                            unknown_card, unknown_own_card, unfinished_line, busy_lock,
		                            harmless,     unusable_guard,   no_guard,        wrong_pins_on_the_card,
		                            card_away_for_a_moment };
	for (size_t i = 0; i < sizeof(steps) / sizeof(steps[0]); i++)
	{
		const pid_t child = fork();
		if (child == 0)
		{
			steps[i]();
			_exit(0);
		}
		int status = 0;
		if (child < 0 || waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
		{
			fprintf(stderr, "step %zu failed\n", i);
			return 1;
		}
	}
	return 0;
}
