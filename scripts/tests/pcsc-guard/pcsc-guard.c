/* macOS: PCSC.framework crashes when a context is released during another call (patch 0042). First
 * a fake framework that notices such a release, then the real one: contexts come and go on some
 * threads while others ask for the state of the readers. Only the fake one has a card, no PIN is
 * involved. */
#include "libwinpr/smartcard/smartcard_pcsc.c"

#include <stdatomic.h>
#include <unistd.h>

#define CHECK(condition)                                                            \
	do                                                                              \
	{                                                                               \
		if (!(condition))                                                           \
		{                                                                           \
			fprintf(stderr, "%s:%d: failed: %s\n", __FILE__, __LINE__, #condition); \
			exit(1);                                                                \
		}                                                                           \
	} while (0)

static atomic_int running, released, overlaps, polls;
static atomic_bool hold;

/* the fake framework's contexts and cards; card n is connected in context n */
static atomic_int established, disconnected, holder, transmitting;
static atomic_bool dead;

static PCSC_LONG fake_release(SCARDCONTEXT context)
{
	if (atomic_load(&running) != 0)
		overlaps++;
	released++;
	(void)context;
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_establish(PCSC_DWORD scope, LPCVOID reserved1, LPCVOID reserved2,
                                LPSCARDCONTEXT context)
{
	(void)scope;
	(void)reserved1;
	(void)reserved2;
	*context = 1000 + ++established;
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_valid(SCARDCONTEXT context)
{
	CHECK(context > 1000);
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_list(SCARDCONTEXT context, LPCSTR groups, LPSTR readers, PCSC_LPDWORD length)
{
	(void)context;
	(void)groups;
	(void)readers;
	*length = 0;
	return (PCSC_LONG)(dead ? SCARD_E_NO_SERVICE : SCARD_E_NO_READERS_AVAILABLE);
}

static atomic_bool hold_connect, connecting;

static PCSC_LONG fake_connect(SCARDCONTEXT context, LPCSTR reader, PCSC_DWORD mode,
                              PCSC_DWORD protocols, LPSCARDHANDLE card, PCSC_LPDWORD protocol)
{
	(void)reader;
	(void)mode;
	(void)protocols;
	if (hold_connect)
	{
		running++;
		connecting = true;
		while (atomic_load(&hold_connect))
			usleep(1000);
		running--;
	}
	*card = (SCARDHANDLE)context;
	*protocol = 1;
	return SCARD_S_SUCCESS;
}

/* like macOS: never waits, and ends the transaction of the handle */
static PCSC_LONG fake_disconnect(SCARDHANDLE card, PCSC_DWORD disposition)
{
	CHECK(disposition == SCARD_LEAVE_CARD);
	CHECK(!atomic_load(&transmitting));
	if (holder == (int)card)
		holder = 0;
	disconnected++;
	return SCARD_S_SUCCESS;
}

/* waits for the transaction of another handle, for a card of another program (99) too */
static PCSC_LONG fake_lock(SCARDHANDLE card)
{
	running++;
	int nobody = 0;
	while (!atomic_compare_exchange_strong(&holder, &nobody, (int)card))
	{
		nobody = 0;
		usleep(1000);
	}
	running--;
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_attrib(SCARDHANDLE card, PCSC_DWORD id, LPBYTE attr, PCSC_LPDWORD length)
{
	(void)card;
	(void)id;
	(void)attr;
	(void)length;
	running++;
	transmitting = 1;
	while (atomic_load(&hold))
		usleep(1000);
	transmitting = 0;
	running--;
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_begin(SCARDHANDLE card)
{
	(void)card;
	running++;
	while (atomic_load(&hold))
		usleep(1000);
	running--;
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_end(SCARDHANDLE card, PCSC_DWORD disposition)
{
	(void)card;
	(void)disposition;
	return SCARD_S_SUCCESS;
}

static PCSC_LONG fake_status(SCARDCONTEXT context, PCSC_DWORD timeout,
                             PCSC_SCARD_READERSTATE* states, PCSC_DWORD count)
{
	(void)context;
	(void)states;
	(void)count;
	CHECK(timeout == 0); /* never waits in the framework */
	polls++;
	return (PCSC_LONG)SCARD_E_TIMEOUT;
}

/* not an initializer: the packed structure would put a pointer where the linker refuses it */
static PCSC_SCARD_READERSTATE reader_state(const char* name)
{
	PCSC_SCARD_READERSTATE state;
	memset(&state, 0, sizeof(state));
	state.szReader = name;
	return state;
}

static UINT64 now(void)
{
	return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000;
}

static SCARDCONTEXT establish(void)
{
	SCARDCONTEXT context = 0;
	CHECK(g_PCSC.pfnSCardEstablishContext(SCARD_SCOPE_SYSTEM, nullptr, nullptr, &context) ==
	      SCARD_S_SUCCESS);
	return context;
}

static PCSC_LONG release(SCARDCONTEXT context)
{
	return g_PCSC.pfnSCardReleaseContext(context);
}

static size_t count_released(void)
{
	size_t count = 0;
	for (const APPLE_CONTEXT* context = g_AppleContexts; context; context = context->next)
		count += context->released ? 1 : 0;
	return count;
}

static void* begin_thread(void* arg)
{
	(void)arg;
	CHECK(g_PCSC.pfnSCardBeginTransaction(1) == SCARD_S_SUCCESS);
	return nullptr;
}

static SCARDCONTEXT waiting_context;

static void* wait_thread(void* arg)
{
	PCSC_SCARD_READERSTATE state = reader_state("reader");
	*(PCSC_LONG*)arg = g_PCSC.pfnSCardGetStatusChange(waiting_context, INFINITE, &state, 1);
	return nullptr;
}

static void test_fake(void)
{
	pthread_t thread;
	PCSC_LONG status = 0;
	PCSC_SCARD_READERSTATE state = reader_state("reader");

	g_PCSC = (PCSCFunctionTable){ .pfnSCardEstablishContext = fake_establish,
	                              .pfnSCardReleaseContext = fake_release,
	                              .pfnSCardBeginTransaction = fake_begin,
	                              .pfnSCardEndTransaction = fake_end,
	                              .pfnSCardGetStatusChange = fake_status,
	                              .pfnSCardCancel = fake_release };
	apple_guard_framework();
	CHECK(!g_PCSC.pfnSCardTransmit); /* a missing function stays missing */

	/* a release waits for the call with a card; that call may wait for EndTransaction of another */
	SCARDCONTEXT contexts[41];
	for (size_t i = 0; i < ARRAYSIZE(contexts); i++)
		contexts[i] = establish();
	hold = true;
	CHECK(pthread_create(&thread, nullptr, begin_thread, nullptr) == 0);
	while (!atomic_load(&running))
		usleep(1000);
	for (size_t i = 0; i < 40; i++)
		CHECK(release(contexts[i]) == SCARD_S_SUCCESS);
	CHECK(g_PCSC.pfnSCardEndTransaction(2, 0) == SCARD_S_SUCCESS);
	CHECK(released == 0);
	hold = false;
	pthread_join(thread, nullptr);
	CHECK(released == 40 && overlaps == 0);
	CHECK(release(contexts[40]) == SCARD_S_SUCCESS && released == 41 && !g_AppleContexts);

	/* the time limit */
	const SCARDCONTEXT other = establish();
	waiting_context = establish();
	UINT64 start = now();
	CHECK(g_PCSC.pfnSCardGetStatusChange(waiting_context, 1, &state, 1) ==
	      (PCSC_LONG)SCARD_E_TIMEOUT);
	CHECK(polls == 1 && now() - start < 100);
	start = now();
	CHECK(g_PCSC.pfnSCardGetStatusChange(waiting_context, 600, &state, 1) ==
	      (PCSC_LONG)SCARD_E_TIMEOUT);
	CHECK(now() - start >= 600 && now() - start < 1500);

	/* cancelled, and ended by the release of its context; another context's does nothing */
	for (int step = 0; step < 2; step++)
	{
		const int before = polls;
		CHECK(pthread_create(&thread, nullptr, wait_thread, &status) == 0);
		while (polls < before + 2)
			usleep(1000);
		CHECK(g_PCSC.pfnSCardCancel(other) == SCARD_S_SUCCESS);
		CHECK(g_AppleWaiters && !g_AppleWaiters->cancelled);
		start = now();
		CHECK((step ? release(waiting_context) : g_PCSC.pfnSCardCancel(waiting_context)) ==
		      SCARD_S_SUCCESS);
		pthread_join(thread, nullptr);
		CHECK(status == (PCSC_LONG)SCARD_E_CANCELLED && now() - start < 200);
		CHECK(!g_AppleWaiters);
	}
	CHECK(g_PCSC.pfnSCardGetStatusChange(waiting_context, 1, &state, 1) ==
	      (PCSC_LONG)SCARD_E_INVALID_HANDLE);
	CHECK(g_PCSC.pfnSCardCancel(waiting_context) == (PCSC_LONG)SCARD_E_INVALID_HANDLE);
	CHECK(release(other) == SCARD_S_SUCCESS && !g_AppleContexts);
}

static void* lock_thread(void* arg)
{
	CHECK(g_PCSC.pfnSCardBeginTransaction(*(SCARDHANDLE*)arg) == SCARD_S_SUCCESS);
	return nullptr;
}

static void* attrib_thread(void* arg)
{
	PCSC_DWORD length = 0;
	CHECK(g_PCSC.pfnSCardGetAttrib(*(SCARDHANDLE*)arg, 0, nullptr, &length) == SCARD_S_SUCCESS);
	return nullptr;
}

static SCARDCONTEXT connecting_context;

static void* connect_thread(void* arg)
{
	SCARDHANDLE card = 0;
	PCSC_DWORD protocol = 0;
	*(PCSC_LONG*)arg = g_PCSC.pfnSCardConnect(connecting_context, "reader", SCARD_SHARE_SHARED, 1,
	                                          &card, &protocol);
	return nullptr;
}

static SCARDHANDLE connect_fake(SCARDCONTEXT context)
{
	SCARDHANDLE card = 0;
	PCSC_DWORD protocol = 0;
	CHECK(g_PCSC.pfnSCardConnect(context, "reader", SCARD_SHARE_SHARED, 1, &card, &protocol) ==
	      SCARD_S_SUCCESS);
	return card;
}

/* Released while a call waits for the card: the release would come only after that call. */
static void test_fake_cards(void)
{
	pthread_t waiting;
	pthread_t busy;

	memset(&g_PCSC, 0, sizeof(g_PCSC));
	g_PCSC.pfnSCardEstablishContext = fake_establish;
	g_PCSC.pfnSCardReleaseContext = fake_release;
	g_PCSC.pfnSCardIsValidContext = fake_valid;
	g_PCSC.pfnSCardListReaders = fake_list;
	g_PCSC.pfnSCardConnect = fake_connect;
	g_PCSC.pfnSCardDisconnect = fake_disconnect;
	g_PCSC.pfnSCardBeginTransaction = fake_lock;
	g_PCSC.pfnSCardGetAttrib = fake_attrib;
	apple_guard_framework();
	released = 0;

	/* the context with the transaction another handle waits for */
	SCARDCONTEXT owner = establish();
	SCARDCONTEXT other = establish();
	SCARDHANDLE first = connect_fake(owner);
	SCARDHANDLE second = connect_fake(other);
	CHECK(g_PCSC.pfnSCardBeginTransaction(first) == SCARD_S_SUCCESS);
	CHECK(pthread_create(&waiting, nullptr, lock_thread, &second) == 0);
	while (!atomic_load(&running))
		usleep(1000);
	CHECK(release(owner) == SCARD_S_SUCCESS);
	pthread_join(waiting, nullptr); /* never ends when the transaction stays */
	CHECK(disconnected == 1 && released == 1 && overlaps == 0 && holder == (int)second);
	CHECK(g_PCSC.pfnSCardDisconnect(second, SCARD_LEAVE_CARD) == SCARD_S_SUCCESS);
	CHECK(release(other) == SCARD_S_SUCCESS);
	CHECK(disconnected == 2 && released == 2 && !g_AppleCards);

	/* the same while a call with its own card runs: disconnected once that ended */
	owner = establish();
	other = establish();
	first = connect_fake(owner);
	second = connect_fake(other);
	CHECK(g_PCSC.pfnSCardBeginTransaction(first) == SCARD_S_SUCCESS);
	hold = true;
	CHECK(pthread_create(&busy, nullptr, attrib_thread, &first) == 0);
	CHECK(pthread_create(&waiting, nullptr, lock_thread, &second) == 0);
	while (running < 2)
		usleep(1000);
	CHECK(release(owner) == SCARD_S_SUCCESS);
	CHECK(disconnected == 2 && released == 2);
	hold = false;
	pthread_join(busy, nullptr);
	pthread_join(waiting, nullptr);
	CHECK(disconnected == 3 && released == 3 && overlaps == 0);
	CHECK(release(other) == SCARD_S_SUCCESS); /* the framework disconnects */
	CHECK(released == 4 && !g_AppleCards && !g_AppleContexts);

	/* a call that waits for a card of another program: contexts do not pile up */
	holder = 99;
	other = establish();
	second = connect_fake(other);
	CHECK(pthread_create(&waiting, nullptr, lock_thread, &second) == 0);
	while (!atomic_load(&running))
		usleep(1000);
	const int before = established;
	for (int i = 0; i < 1000; i++)
	{
		SCARDCONTEXT context = 0;
		CHECK(PCSC_SCardEstablishContext(SCARD_SCOPE_SYSTEM, nullptr, nullptr, &context) ==
		      SCARD_S_SUCCESS);
		SCARDHANDLE card = 0;
		DWORD protocol = 0;
		CHECK(PCSC_SCardConnectA(context, "reader", SCARD_SHARE_SHARED, SCARD_PROTOCOL_T1, &card,
		                         &protocol) == SCARD_S_SUCCESS);
		CHECK(PCSC_GetCardContextData(context) && PCSC_GetCardHandleData(card));
		CHECK(PCSC_SCardReleaseContext(context) == SCARD_S_SUCCESS);
		CHECK(!PCSC_GetCardContextData(context) && !PCSC_GetCardHandleData(card));
	}
	CHECK(established == before + 2 && count_released() == 2 && released == 4);

	/* released twice, before and after someone else got it: the new owner keeps it */
	const SCARDCONTEXT old = establish();
	CHECK(release(old) == SCARD_S_SUCCESS);
	CHECK(release(old) == (PCSC_LONG)SCARD_E_INVALID_HANDLE);
	CHECK(g_PCSC.pfnSCardIsValidContext(old) == (PCSC_LONG)SCARD_E_INVALID_HANDLE);
	const SCARDCONTEXT owned = establish();
	CHECK(owned != old && established == before + 2 && count_released() == 1);
	CHECK(release(old) == (PCSC_LONG)SCARD_E_INVALID_HANDLE);
	CHECK(g_PCSC.pfnSCardIsValidContext(owned) == SCARD_S_SUCCESS && count_released() == 1);

	/* released while it connects to a card */
	hold_connect = true;
	connecting_context = establish();
	PCSC_LONG status = 0;
	CHECK(pthread_create(&busy, nullptr, connect_thread, &status) == 0);
	while (!atomic_load(&connecting))
		usleep(1000);
	const int cards = disconnected;
	CHECK(release(connecting_context) == SCARD_S_SUCCESS);
	hold_connect = false;
	pthread_join(busy, nullptr);
	CHECK(status == (PCSC_LONG)SCARD_E_CANCELLED && disconnected == cards + 1);

	/* not one whose service is gone */
	dead = true;
	const int contexts = established;
	const SCARDCONTEXT fresh = establish();
	CHECK(established == contexts + 1);

	/* the released ones go, the others stay */
	CHECK(released == 4);
	holder = 0;
	pthread_join(waiting, nullptr);
	CHECK(count_released() == 0 && overlaps == 0);
	CHECK(g_PCSC.pfnSCardIsValidContext(owned) == SCARD_S_SUCCESS);
	CHECK(release(owned) == SCARD_S_SUCCESS && release(fresh) == SCARD_S_SUCCESS);
	CHECK(release(other) == SCARD_S_SUCCESS && !g_AppleCards && !g_AppleContexts);
	CHECK(released == established - 43); /* each once; 43 in test_fake */
}

static atomic_bool stop;
static atomic_long cycles, asked;

static void* churn_thread(void* arg)
{
	(void)arg;
	while (!atomic_load(&stop))
	{
		SCARDCONTEXT context = 0;
		if (PCSC_SCardEstablishContext(SCARD_SCOPE_SYSTEM, nullptr, nullptr, &context) !=
		    SCARD_S_SUCCESS)
			continue;
		usleep(300);
		CHECK(PCSC_SCardReleaseContext(context) == SCARD_S_SUCCESS);
		cycles++;
	}
	return nullptr;
}

static void* ask_thread(void* arg)
{
	(void)arg;
	SCARDCONTEXT context = 0;
	CHECK(g_PCSC.pfnSCardEstablishContext(SCARD_SCOPE_SYSTEM, nullptr, nullptr, &context) ==
	      SCARD_S_SUCCESS);
	while (!atomic_load(&stop))
	{
		PCSC_SCARD_READERSTATE state = reader_state("no such reader");
		PCSC_LONG status = g_PCSC.pfnSCardGetStatusChange(context, 1, &state, 1);
		(void)status;
		/* counted as a call with a card: releases wait for it; the handle does not exist */
		status = g_PCSC.pfnSCardEndTransaction(0x7ffffff0, 0);
		(void)status;
		asked++;
	}
	CHECK(g_PCSC.pfnSCardReleaseContext(context) == SCARD_S_SUCCESS);
	return nullptr;
}

static void test_framework(void)
{
	pthread_t threads[6];
	SCARDCONTEXT context = 0;

	CHECK(PCSC_InitializeSCardApi() == 1);
	if (g_PCSC.pfnSCardEstablishContext(SCARD_SCOPE_SYSTEM, nullptr, nullptr, &context) !=
	    SCARD_S_SUCCESS)
	{
		puts("no smart card service here: the framework is not tested");
		return;
	}
	CHECK(g_PCSC.pfnSCardReleaseContext(context) == SCARD_S_SUCCESS);
	for (size_t i = 0; i < ARRAYSIZE(threads); i++)
		CHECK(pthread_create(&threads[i], nullptr, (i % 2) ? ask_thread : churn_thread, nullptr) ==
		      0);
	sleep(8);
	stop = true;
	for (size_t i = 0; i < ARRAYSIZE(threads); i++)
		pthread_join(threads[i], nullptr);
	printf("PCSC.framework: %ld contexts released during %ld calls\n", (long)cycles, (long)asked);
	CHECK(cycles > 100 && asked > 100 && !g_AppleContexts);
}

int main(void)
{
	alarm(60); /* a wait nobody ends fails the test */
	test_fake();
	test_fake_cards();
	test_framework();
	return 0;
}
