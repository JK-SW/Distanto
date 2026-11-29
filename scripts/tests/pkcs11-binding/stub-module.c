/* A PKCS#11 module linked to the stub PC/SC library, as a card module is linked to libpcsclite:
 * C_Initialize succeeds only when its SCardEstablishContext is the stub's (patch 0025), not the
 * function of the same name WinPR exports. */
#include <stddef.h>

#define STUB_CONTEXT 0x5a17c0deL
#define CKR_OK 0UL
#define CKR_GENERAL_ERROR 5UL

long SCardEstablishContext(unsigned long scope, const void* reserved1, const void* reserved2,
                           long* context);

typedef unsigned long (*ck_fn)(void*);

/* CK_FUNCTION_LIST: the version, then the functions in the order of the standard (68 in 2.40);
 * WinPR calls C_Initialize when it opens the module and C_Finalize when it frees it. */
struct function_list
{
	unsigned char version[2];
	ck_fn functions[68];
};

static unsigned long initialize(void* args)
{
	(void)args;
	long context = 0;
	if (SCardEstablishContext(2 /* SCARD_SCOPE_SYSTEM */, NULL, NULL, &context) != 0)
		return CKR_GENERAL_ERROR;
	return context == STUB_CONTEXT ? CKR_OK : CKR_GENERAL_ERROR;
}

static unsigned long finalize(void* reserved)
{
	(void)reserved;
	return CKR_OK;
}

static struct function_list list = { { 2, 40 }, { initialize, finalize } };

unsigned long C_GetFunctionList(struct function_list** out);

unsigned long C_GetFunctionList(struct function_list** out)
{
	*out = &list;
	return CKR_OK;
}
