/* Patch 0026: a process that reads a password or PIN through FREERDP_ASKPASS is excluded from core
 * dumps (and ptrace) from then on, not before (the desktop portal refuses such a process). */
#include <freerdp/utils/passphrase.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>

int main(void)
{
	char buf[64] = { 0 };
	if (prctl(PR_GET_DUMPABLE, 0, 0, 0, 0) != 1)
	{
		(void)fprintf(stderr, "excluded from core dumps before reading the PIN\n");
		return 1;
	}
	const char* pin = freerdp_passphrase_read(NULL, "PIN", buf, sizeof(buf), 0);
	if (!pin || strcmp(pin, "1234") != 0)
	{
		(void)fprintf(stderr, "the askpass answer was not read\n");
		return 1;
	}
	if (prctl(PR_GET_DUMPABLE, 0, 0, 0, 0) != 0)
	{
		(void)fprintf(stderr, "still in core dumps while holding the PIN\n");
		return 1;
	}
	return 0;
}
