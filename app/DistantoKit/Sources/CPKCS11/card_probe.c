#include "card_probe.h"

#include <dlfcn.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#include "pkcs11.h"

#define MAX_SLOTS 16
/* A safety limit: real tokens hold a few certificates. */
#define MAX_CERTIFICATES 4096
#define MAX_CERTIFICATE_LENGTH 16384
#define MAX_ID_LENGTH 256

/// Whether the token holds a key object with this CKA_ID: the private key (often visible only after
/// logging in, e.g. ProID+) or the public key stored with it. Certificates of certification
/// authorities have none; some middleware shows no key objects at all before logging in.
static int has_key(CK_FUNCTION_LIST_PTR p11, CK_SESSION_HANDLE session, unsigned char* id, CK_ULONG id_length)
{
	CK_OBJECT_CLASS classes[] = { CKO_PRIVATE_KEY, CKO_PUBLIC_KEY };
	for (size_t index = 0; index < sizeof(classes) / sizeof(classes[0]); index++)
	{
		CK_ATTRIBUTE search[] = { { CKA_CLASS, &classes[index], sizeof(classes[index]) },
			                      { CKA_ID, id, id_length } };
		CK_OBJECT_HANDLE key = CK_INVALID_HANDLE;
		CK_ULONG count = 0;
		if (p11->C_FindObjectsInit(session, search, 2) != CKR_OK)
			continue;
		if (p11->C_FindObjects(session, &key, 1, &count) != CKR_OK)
			count = 0;
		(void)p11->C_FindObjectsFinal(session);
		if (count > 0)
			return 1;
	}
	return 0;
}

/// Called for a certificate of a token; nonzero stops.
typedef int (*certificate_handler)(const unsigned char* der, unsigned long length, int has_key, void* context);

/// Whether the call failed because of the card or its driver, not because of the object asked about.
static int is_failure(CK_RV rv)
{
	return rv != CKR_OK && rv != CKR_ATTRIBUTE_SENSITIVE && rv != CKR_ATTRIBUTE_TYPE_INVALID &&
	       rv != CKR_BUFFER_TOO_SMALL;
}

/// The handles of all certificate objects of the session's token (freed by the caller), or NULL.
static CK_OBJECT_HANDLE* find_certificates(CK_FUNCTION_LIST_PTR p11, CK_SESSION_HANDLE session, CK_ULONG* count,
                                           int* cut_off, CK_RV* error)
{
	*count = 0;
	CK_OBJECT_CLASS certificate_class = CKO_CERTIFICATE;
	CK_ATTRIBUTE search[] = { { CKA_CLASS, &certificate_class, sizeof(certificate_class) } };
	*error = p11->C_FindObjectsInit(session, search, 1);
	if (*error != CKR_OK)
		return NULL;
	CK_ULONG capacity = 16;
	CK_OBJECT_HANDLE* objects = malloc(capacity * sizeof(*objects));
	/* A module may return the objects in parts. */
	while (objects)
	{
		if (*count == capacity)
		{
			if (capacity == MAX_CERTIFICATES)
			{
				CK_OBJECT_HANDLE more = CK_INVALID_HANDLE;
				CK_ULONG found = 0;
				if (p11->C_FindObjects(session, &more, 1, &found) == CKR_OK && found > 0 && cut_off)
					*cut_off = 1;
				break;
			}
			capacity *= 2;
			CK_OBJECT_HANDLE* larger = realloc(objects, capacity * sizeof(*objects));
			if (!larger)
				break;
			objects = larger;
		}
		CK_ULONG found = 0;
		*error = p11->C_FindObjects(session, objects + *count, capacity - *count, &found);
		if (*error != CKR_OK || found == 0)
			break;
		*count += found;
	}
	(void)p11->C_FindObjectsFinal(session);
	return objects;
}

/// Passes the DER value of the certificates of the token in the slot to `handle` (no login) until it
/// returns nonzero, and returns that. With `look_for_keys` it also says whether a key is on the
/// token with the certificate (`has_key`, more searches), else it passes 0. `error` (may be NULL) gets
/// the PKCS#11 value when the token could not be read at all: that is no token without certificates.
static int each_certificate(CK_FUNCTION_LIST_PTR p11, CK_SLOT_ID slot, int look_for_keys, int* cut_off,
                            CK_RV* error, certificate_handler handle, void* context)
{
	CK_SESSION_HANDLE session = CK_INVALID_HANDLE;
	CK_RV rv = p11->C_OpenSession(slot, CKF_SERIAL_SESSION, NULL, NULL, &session);
	if (rv != CKR_OK)
	{
		if (error)
			*error = rv;
		return 0;
	}
	CK_ULONG count = 0;
	CK_OBJECT_HANDLE* objects = find_certificates(p11, session, &count, cut_off, &rv);
	if (error && rv != CKR_OK)
		*error = rv;
	int stop = 0;
	unsigned char value[MAX_CERTIFICATE_LENGTH];
	unsigned char id[MAX_ID_LENGTH];
	for (CK_ULONG index = 0; objects && index < count && !stop; index++)
	{
		CK_ATTRIBUTE attribute = { CKA_VALUE, value, sizeof(value) };
		rv = p11->C_GetAttributeValue(session, objects[index], &attribute, 1);
		if (error && is_failure(rv))
			*error = rv;
		if (rv != CKR_OK ||
		    attribute.ulValueLen == CK_UNAVAILABLE_INFORMATION || attribute.ulValueLen > sizeof(value))
			continue;
		int key = 0;
		if (look_for_keys)
		{
			/* Without an identifier no key can be told to belong to it. */
			CK_ATTRIBUTE identifier = { CKA_ID, id, sizeof(id) };
			key = p11->C_GetAttributeValue(session, objects[index], &identifier, 1) == CKR_OK &&
			      identifier.ulValueLen != CK_UNAVAILABLE_INFORMATION && identifier.ulValueLen > 0 &&
			      identifier.ulValueLen <= sizeof(id) && has_key(p11, session, id, identifier.ulValueLen);
		}
		stop = handle(value, attribute.ulValueLen, key, context);
	}
	free(objects);
	(void)p11->C_CloseSession(session);
	return stop;
}

typedef struct {
	cg_certificate_matcher matches;
	void* context;
} matching;

static int match_one(const unsigned char* der, unsigned long length, int has_key, void* context)
{
	(void)has_key;
	matching* matcher = context;
	return matcher->matches(der, length, matcher->context);
}

/// Whether the token in the slot holds a certificate the matcher accepts (no login).
static int token_has_certificate(CK_FUNCTION_LIST_PTR p11, CK_SLOT_ID slot, cg_certificate_matcher matches,
                                 void* context)
{
	matching matcher = { matches, context };
	return each_certificate(p11, slot, 0, NULL, NULL, match_one, &matcher) != 0;
}

typedef struct {
	cg_certificate_visitor visit;
	CK_SLOT_ID slot;
	void* context;
	unsigned long visited;
} visiting;

static int visit_one(const unsigned char* der, unsigned long length, int has_key, void* context)
{
	visiting* visitor = context;
	visitor->visited++;
	visitor->visit(der, length, visitor->slot, has_key, visitor->context);
	return 0;
}

/// Passes every certificate of the token in the slot to the visitor (no login), saying whether a key
/// is with it. Returns how many; `error` as for `each_certificate`.
static unsigned long visit_certificates(CK_FUNCTION_LIST_PTR p11, CK_SLOT_ID slot, cg_certificate_visitor visit,
                               void* context, int* cut_off, CK_RV* error)
{
	visiting visitor = { visit, slot, context, 0 };
	(void)each_certificate(p11, slot, 1, cut_off, error, visit_one, &visitor);
	return visitor.visited;
}

/* Copies a blank padded PKCS#11 text field into a NUL terminated string without the padding. */
static void copy_padded(char* target, const unsigned char* source, size_t length)
{
	memcpy(target, source, length);
	while (length > 0 && (target[length - 1] == ' ' || target[length - 1] == '\0'))
		length--;
	target[length] = '\0';
}

static cg_card_probe_result probe(const char* module_path, cg_certificate_matcher matches, void* context,
                                  cg_certificate_visitor visit, void* visit_context);

cg_card_probe_result cg_card_probe(const char* module_path)
{
	return probe(module_path, NULL, NULL, NULL, NULL);
}

cg_card_probe_result cg_card_probe_matching(const char* module_path, cg_certificate_matcher matches,
                                            void* context)
{
	return probe(module_path, matches, context, NULL, NULL);
}

cg_card_probe_result cg_card_probe_reading(const char* module_path, cg_certificate_visitor visit,
                                           void* context)
{
	return probe(module_path, NULL, NULL, visit, context);
}

static cg_card_probe_result probe(const char* module_path, cg_certificate_matcher matches, void* context,
                                  cg_certificate_visitor visit, void* visit_context)
{
	cg_card_probe_result result;
	memset(&result, 0, sizeof(result));
	result.error = -1;
	void* module = dlopen(module_path, RTLD_NOW | RTLD_LOCAL);
	if (!module)
		return result;

	CK_C_GetFunctionList get_function_list =
	    (CK_C_GetFunctionList)dlsym(module, "C_GetFunctionList");
	CK_FUNCTION_LIST_PTR p11 = NULL;
	if (!get_function_list || get_function_list(&p11) != CKR_OK || !p11)
		goto unload;

	CK_RV rv = p11->C_Initialize(NULL);
	if (rv != CKR_OK && rv != CKR_CRYPTOKI_ALREADY_INITIALIZED)
	{
		result.error = (long)rv;
		return result;
	}

	CK_INFO library;
	if (p11->C_GetInfo(&library) == CKR_OK)
	{
		copy_padded(result.library_manufacturer, library.manufacturerID, sizeof(library.manufacturerID));
		copy_padded(result.library_description, library.libraryDescription,
		            sizeof(library.libraryDescription));
		result.library_version[0] = library.libraryVersion.major;
		result.library_version[1] = library.libraryVersion.minor;
	}

	CK_SLOT_ID slots[MAX_SLOTS];
	CK_ULONG slot_count = MAX_SLOTS;
	rv = p11->C_GetSlotList(CK_TRUE, slots, &slot_count);
	if (rv != CKR_OK)
	{
		result.error = (long)rv;
		goto finalize;
	}

	result.error = 0;
	result.tokens = slot_count;
	if (slot_count > 0)
	{
		CK_ULONG chosen = 0;
		CK_ULONG described = 0;
		if (slot_count > 1 && matches)
		{
			for (CK_ULONG index = 0; index < slot_count; index++)
			{
				if (token_has_certificate(p11, slots[index], matches, context))
				{
					chosen = index;
					result.matched_token = 1;
					break;
				}
			}
		}
		for (CK_ULONG index = 0; index < slot_count; index++)
		{
			CK_TOKEN_INFO info;
			if (p11->C_GetTokenInfo(slots[index], &info) != CKR_OK)
			{
				/* Without the info of the token with the certificate, fall back to all tokens. */
				if (index == chosen)
					result.matched_token = 0;
				continue;
			}
			result.any_token_flags |= info.flags;
			if (index == chosen)
			{
				result.pin_min_length = info.ulMinPinLen;
				result.pin_max_length = info.ulMaxPinLen;
				result.token_flags = info.flags;
				copy_padded(result.token_manufacturer, info.manufacturerID, sizeof(info.manufacturerID));
				copy_padded(result.token_model, info.model, sizeof(info.model));
				result.token_hardware_version[0] = info.hardwareVersion.major;
				result.token_hardware_version[1] = info.hardwareVersion.minor;
				result.token_firmware_version[0] = info.firmwareVersion.major;
				result.token_firmware_version[1] = info.firmwareVersion.minor;
			}
		}
		if (visit)
		{
			CK_RV failed = CKR_OK;
			unsigned long visited = 0;
			int partly_read = 0;
			result.tokens = 0;
			for (CK_ULONG index = 0; index < slot_count; index++)
			{
				CK_RV error = CKR_OK;
				const unsigned long count = visit_certificates(p11, slots[index], visit, visit_context,
				                                               &result.certificates_cut_off, &error);
				/* A card this module does not know is none of its tokens. */
				if (error == CKR_TOKEN_NOT_RECOGNIZED)
					continue;
				if (result.tokens++ == 0)
					described = index;
				visited += count;
				if (error == CKR_OK)
					continue;
				failed = error;
				partly_read |= count > 0;
			}
			/* What another token holds is still worth having, a part of a token's certificates is not. */
			if (failed != CKR_OK && (visited == 0 || partly_read))
				result.error = (long)failed;
		}
		CK_SLOT_INFO slot;
		if (p11->C_GetSlotInfo(slots[described], &slot) == CKR_OK)
		{
			copy_padded(result.slot_description, slot.slotDescription, sizeof(slot.slotDescription));
		}
	}

finalize:
	(void)p11->C_Finalize(NULL);
	/* An initialized module stays loaded: a thread of its own may still run (ProID+, e.g. when the card is
	 * taken out meanwhile), and without the module's code it crashes. The process is short-lived. */
	return result;
unload:
	dlclose(module);
	return result;
}
