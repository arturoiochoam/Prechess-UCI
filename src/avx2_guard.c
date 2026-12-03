/*
 * Prechess UCI x86-64-v3 (AVX2/BMI/BMI2/FMA/POPCNT) Startup CPU Guard.
 * MUST be compiled with baseline -march=x86-64 -mtune=generic so no VEX/AVX2
 * instructions execute before CPUID/XGETBV verification completes.
 */

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

__attribute__((constructor(101), used))
void prechess_check_avx2_cpu(void) {
    __builtin_cpu_init();
    if (!__builtin_cpu_supports("avx2") ||
        !__builtin_cpu_supports("bmi") ||
        !__builtin_cpu_supports("bmi2") ||
        !__builtin_cpu_supports("fma") ||
        !__builtin_cpu_supports("popcnt")) {
        const char *msg =
            "info string ERROR: This Prechess UCI binary requires an x86-64-v3 "
            "(AVX2/BMI/BMI2/FMA/POPCNT) CPU with OSXSAVE enabled.\n"
            "info string Run prechess-0.9.9.17.41-FIX-win64-universal.exe on this machine.\n";
        fputs(msg, stdout);
        fflush(stdout);
        fputs(msg, stderr);
        fflush(stderr);
        _exit(1);
    }
}
