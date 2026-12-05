/* cpu_smoke.c: sets value and returns 0, so cpu_start.S writes done and pass (cpu_smoke_test). */
#include "cpu_prog.h"

int main(void)
{
	VALUE = 0x12345678u;
	return 0;
}
