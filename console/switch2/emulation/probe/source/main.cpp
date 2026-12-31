// SPDX-License-Identifier: GPL-3.0-or-later
// Small Switch 2 probe NRO for emulator smoke tests. Writes its result to
// sdmc:/s2probe.log so Eglantine can be checked without a screenshot.
#include <cstdio>
#include <switch.h>
#include "switch2_probe.h"

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    consoleInit(NULL);
    auto result = plz::console::switch2probe::probeSwitch2(true);
    std::printf("S2PROBE detail=%s\n", result.detail.c_str());
    FILE *f = std::fopen("sdmc:/s2probe.log", "w");
    if (f) {
        std::fprintf(f, "detail=%s\n", result.detail.c_str());
        std::fclose(f);
    }
    consoleUpdate(NULL);
    svcSleepThread(2000000000ULL);
    consoleExit(NULL);
    return 0;
}
