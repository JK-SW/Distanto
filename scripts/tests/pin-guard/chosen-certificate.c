/* Only the certificate chosen by the app is used, also when the card has no other one (patch 0040):
 * the PIN belongs to its card. The client's source is included, so its internal function can be
 * called; FreeRDP's emulated card stands for the real one.
 * Usage: chosen-certificate <certificate.pem> <key.pem> */
#include "smartcardlogon.c"

#include <stdio.h>

/* Not exported by the library; only the real card's certificates go through it. */
X509* freerdp_certificate_get_x509(rdpCertificate* certificate)
{
	(void)certificate;
	abort();
}

static char* contents(const char* path)
{
	static char buffer[2][16384];
	static int used = 0;
	char* text = buffer[used++];
	FILE* file = fopen(path, "r");
	if (!file)
		return NULL;
	text[fread(text, 1, sizeof(buffer[0]) - 1, file)] = '\0';
	fclose(file);
	return text;
}

/* The certificates offered for the sign-in; the fingerprint of the first one in `found`. */
static size_t certificates(const rdpSettings* settings, const char* chosen, char found[41])
{
	SmartcardCertInfo** list = NULL;
	size_t count = 99;
	if (chosen)
		setenv("FREERDP_SMARTCARD_CERT_SHA1", chosen, 1);
	else
		unsetenv("FREERDP_SMARTCARD_CERT_SHA1");
	if (!smartcard_enumerateChosenCerts(settings, &list, &count, TRUE))
		return 99;
	if (count > 0)
	{
		char* hex = winpr_BinToHexString(list[0]->sha1Hash, sizeof(list[0]->sha1Hash), FALSE);
		snprintf(found, 41, "%s", hex ? hex : "");
		free(hex);
	}
	smartcardCertList_Free(list, count);
	return count;
}

int main(int argc, char* argv[])
{
	char found[41] = { 0 };
	char again[41] = { 0 };
	char other[41] = { 0 };
	rdpSettings* settings = freerdp_settings_new(0);
	if (argc != 3 || !settings ||
	    !freerdp_settings_set_bool(settings, FreeRDP_SmartcardEmulation, TRUE) ||
	    !freerdp_settings_set_string(settings, FreeRDP_SmartcardCertificate, contents(argv[1])) ||
	    !freerdp_settings_set_string(settings, FreeRDP_SmartcardPrivateKey, contents(argv[2])))
		return 2;
	if (certificates(settings, NULL, found) != 1 || strlen(found) != 40)
	{
		fprintf(stderr, "the card's certificate was not found\n");
		return 1;
	}
	if (certificates(settings, found, again) != 1 || strcmp(found, again) != 0)
	{
		fprintf(stderr, "the chosen certificate was not used\n");
		return 1;
	}
	memcpy(other, found, sizeof(other));
	other[0] = (other[0] == '0') ? '1' : '0';
	if (certificates(settings, other, again) != 0)
	{
		fprintf(stderr, "another certificate than the chosen one was used\n");
		return 1;
	}
	freerdp_settings_free(settings);
	return 0;
}
