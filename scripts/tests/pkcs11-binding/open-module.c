/* Opens a PKCS#11 module through WinPR as the smart card logon does (patch 0025 test).
 * Usage: open-module MODULE; exit status 0 when WinPR could open and initialize it. */
#include <stdio.h>

#include <winpr/error.h>
#include <winpr/ncrypt.h>

int main(int argc, char** argv)
{
	if (argc != 2)
	{
		fprintf(stderr, "usage: %s MODULE\n", argv[0]);
		return 2;
	}
	LPCSTR paths[] = { argv[1], NULL };
	NCRYPT_PROV_HANDLE provider = 0;
	SECURITY_STATUS status = winpr_NCryptOpenStorageProviderEx(
	    &provider, MS_SMART_CARD_KEY_STORAGE_PROVIDER, 0, paths);
	if (status != ERROR_SUCCESS)
	{
		fprintf(stderr, "opening %s failed: 0x%08x\n", argv[1], (unsigned)status);
		return 1;
	}
	NCryptFreeObject((NCRYPT_HANDLE)provider);
	return 0;
}
