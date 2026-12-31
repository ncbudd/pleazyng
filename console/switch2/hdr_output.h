// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdbool.h>
#include "gfx.h"

// Native Switch 2 HDR composite: the UI is rendered into an RGBA8 target and
// matched with up to four HDR video panes, then encoded as BT.2020 PQ in the
// RGB10A2_PQ swapchain. GLuint is an unsigned int on GLES.
void plzHdrRenderSetup(void);
void plzHdrRenderTeardown(void);
bool plzHdrRenderBegin(int width, int height);
void plzHdrRenderEnd(void);
void plzHdrRenderPane(unsigned int tex_y, unsigned int tex_uv, const GfxVideoFrame *frame, float x, float y,
                      float w, float h);
void plzHdrRenderClear(void);
