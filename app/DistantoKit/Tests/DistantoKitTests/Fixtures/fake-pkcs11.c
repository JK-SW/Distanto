// A PKCS#11 module with one token in "Example Reader 0" (slot 7) holding two certificates with a key
// and a certification authority's without one, for the tests of
// reading a card (`PKCS11CardReadingTests` compiles it with the system's C compiler).
#include <string.h>

#include "pkcs11.h"

typedef struct {
	CK_OBJECT_HANDLE handle;
	CK_OBJECT_CLASS class;
	const char* id;
	const unsigned char* value;
	CK_ULONG length;
} object;

static const unsigned char first[] = { 0x30, 0x03, 0x01, 0x02, 0x03 };
static const unsigned char second[] = { 0x30, 0x02, 0x04, 0x05 };
static const unsigned char authority[] = { 0x30, 0x01, 0x09 };
/* The first certificate's public key and the second's private key; the authority has no key. */
static const object objects[] = {
	{ 1, CKO_CERTIFICATE, "a", first, sizeof(first) },
	{ 2, CKO_CERTIFICATE, "b", second, sizeof(second) },
	{ 3, CKO_CERTIFICATE, "c", authority, sizeof(authority) },
	{ 11, CKO_PUBLIC_KEY, "a", NULL, 0 },
	{ 12, CKO_PRIVATE_KEY, "b", NULL, 0 },
};
#define OBJECTS (sizeof(objects) / sizeof(objects[0]))

static CK_OBJECT_CLASS wanted_class;
static char wanted_id[8];
static size_t next;

static void pad(unsigned char* field, size_t size, const char* text)
{
	memset(field, ' ', size);
	memcpy(field, text, strlen(text));
}

static CK_RV initialize(CK_VOID_PTR args) { (void)args; return CKR_OK; }
static CK_RV finalize(CK_VOID_PTR reserved) { (void)reserved; return CKR_OK; }

static CK_RV get_info(CK_INFO_PTR info)
{
	memset(info, 0, sizeof(*info));
	pad(info->manufacturerID, sizeof(info->manufacturerID), "Example Corp");
	pad(info->libraryDescription, sizeof(info->libraryDescription), "Example PKCS#11");
	info->libraryVersion.major = 1;
	return CKR_OK;
}

static CK_RV get_slot_list(CK_BBOOL present, CK_SLOT_ID_PTR slots, CK_ULONG_PTR count)
{
	(void)present;
	if (slots && *count > 0)
		slots[0] = 7;
	*count = 1;
	return CKR_OK;
}

static CK_RV get_slot_info(CK_SLOT_ID slot, CK_SLOT_INFO_PTR info)
{
	(void)slot;
	memset(info, 0, sizeof(*info));
	pad(info->slotDescription, sizeof(info->slotDescription), "Example Reader 0");
	return CKR_OK;
}

static CK_RV get_token_info(CK_SLOT_ID slot, CK_TOKEN_INFO_PTR info)
{
	(void)slot;
	memset(info, 0, sizeof(*info));
	pad(info->manufacturerID, sizeof(info->manufacturerID), "Example Corp");
	pad(info->model, sizeof(info->model), "Example Card");
	info->ulMinPinLen = 4;
	info->ulMaxPinLen = 8;
	return CKR_OK;
}

static CK_RV open_session(CK_SLOT_ID slot, CK_FLAGS flags, CK_VOID_PTR application, CK_NOTIFY notify,
                          CK_SESSION_HANDLE_PTR session)
{
	(void)slot, (void)flags, (void)application, (void)notify;
#ifdef SESSION_ERROR
	return SESSION_ERROR;
#endif
	*session = 1;
	return CKR_OK;
}

static CK_RV close_session(CK_SESSION_HANDLE session) { (void)session; return CKR_OK; }

static CK_RV find_init(CK_SESSION_HANDLE session, CK_ATTRIBUTE_PTR search, CK_ULONG count)
{
	(void)session;
	wanted_class = (CK_OBJECT_CLASS)-1;
	wanted_id[0] = '\0';
	for (CK_ULONG index = 0; index < count; index++)
	{
		if (search[index].type == CKA_CLASS)
			wanted_class = *(CK_OBJECT_CLASS*)search[index].pValue;
		else if (search[index].type == CKA_ID && search[index].ulValueLen < sizeof(wanted_id))
		{
			memcpy(wanted_id, search[index].pValue, search[index].ulValueLen);
			wanted_id[search[index].ulValueLen] = '\0';
		}
	}
	next = 0;
	return CKR_OK;
}

/* One object per call: the caller must ask until there are no more. */
static CK_RV find(CK_SESSION_HANDLE session, CK_OBJECT_HANDLE_PTR found, CK_ULONG maximum, CK_ULONG_PTR count)
{
	(void)session;
	*count = 0;
#ifdef FIND_ERROR_AT
	if (wanted_class == CKO_CERTIFICATE && next >= FIND_ERROR_AT)
		return CKR_DEVICE_ERROR;
#endif
	for (; next < OBJECTS && maximum > 0; next++)
	{
		if (objects[next].class == wanted_class && (!wanted_id[0] || strcmp(objects[next].id, wanted_id) == 0))
		{
			found[0] = objects[next++].handle;
			*count = 1;
			break;
		}
	}
	return CKR_OK;
}

static CK_RV find_final(CK_SESSION_HANDLE session)
{
	(void)session;
	return CKR_OK;
}

static CK_RV get_attribute(CK_SESSION_HANDLE session, CK_OBJECT_HANDLE handle, CK_ATTRIBUTE_PTR attributes,
                           CK_ULONG count)
{
	(void)session;
	const object* chosen = NULL;
	for (size_t index = 0; index < OBJECTS; index++)
		if (objects[index].handle == handle)
			chosen = &objects[index];
	if (!chosen)
		return CKR_OBJECT_HANDLE_INVALID;
	for (CK_ULONG index = 0; index < count; index++)
	{
		const void* value = chosen->value;
		CK_ULONG length = chosen->length;
		if (attributes[index].type == CKA_ID)
		{
			value = chosen->id;
			length = strlen(chosen->id);
		}
		else if (attributes[index].type != CKA_VALUE || !value)
			return CKR_ATTRIBUTE_TYPE_INVALID;
		if (attributes[index].ulValueLen < length)
			return CKR_BUFFER_TOO_SMALL;
		memcpy(attributes[index].pValue, value, length);
		attributes[index].ulValueLen = length;
	}
	return CKR_OK;
}

static CK_FUNCTION_LIST functions;

CK_RV C_GetFunctionList(CK_FUNCTION_LIST_PTR_PTR list)
{
	functions.version.major = 2;
	functions.version.minor = 20;
	functions.C_Initialize = initialize;
	functions.C_Finalize = finalize;
	functions.C_GetInfo = get_info;
	functions.C_GetSlotList = get_slot_list;
	functions.C_GetSlotInfo = get_slot_info;
	functions.C_GetTokenInfo = get_token_info;
	functions.C_OpenSession = open_session;
	functions.C_CloseSession = close_session;
	functions.C_FindObjectsInit = find_init;
	functions.C_FindObjects = find;
	functions.C_FindObjectsFinal = find_final;
	functions.C_GetAttributeValue = get_attribute;
	*list = &functions;
	return CKR_OK;
}
