/* A stand-in for libpcsclite: SCardEstablishContext under the same name as pcsc-lite's (and
 * WinPR's), returning a context only this library hands out. */

#define STUB_CONTEXT 0x5a17c0deL

long SCardEstablishContext(unsigned long scope, const void* reserved1, const void* reserved2,
                           long* context);

long SCardEstablishContext(unsigned long scope, const void* reserved1, const void* reserved2,
                           long* context)
{
	(void)scope;
	(void)reserved1;
	(void)reserved2;
	*context = STUB_CONTEXT;
	return 0;
}
