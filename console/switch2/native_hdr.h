// SPDX-License-Identifier: GPL-3.0-or-later
// Native Switch 2 HDR output: VI2 HDR status, RC10A2 swapchain selection
// through GSV image creation, persisted trial state, and frame accounting.
#pragma once
#include <stdbool.h>

void plzHdrInit(const char *config_folder);
void plzHdrPoll(int width, int height);
void plzHdrSetEnabled(bool enabled);
void plzHdrShutdown(void);
void plzHdrSetRenderReady(bool ready);
void plzHdrNoteContent(bool hdr);
void plzHdrComposited(unsigned panes);
// Four simultaneous HDR panes, sampled over the same window as the decoders.
typedef struct { unsigned swaps, longestGapMs; } PlzHdrGridStats;
void plzHdrGridSample(void);
PlzHdrGridStats plzHdrGridStats(void);
void plzHdrSwap(bool success);
void plzHdrStartSession(void);
unsigned plzHdrSwaps(void);
unsigned plzHdrSwapFailures(void);
void plzHdrRenderFailed(void);
bool plzHdrActive(void);
float plzHdrPeak(void);
float plzHdrWhite(void);
