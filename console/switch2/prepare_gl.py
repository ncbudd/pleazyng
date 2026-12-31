"""Per-source GPU video texture cache and frame identity for the Switch 2 build."""

VIDEO_SLOTS = 5

SECTION = r'''static VideoProgram g_video_sdr, g_video_hdr;
bool plzHdrShaderReady(void) { return g_video_hdr.program != 0; }
static GLuint g_video_program, g_video_vao, g_video_vbo;

typedef struct {
    GLuint tex[2];
    int w, h;
    unsigned id, source, used;
    bool wide, has_frame;
} VideoSlot;
#define VIDEO_SLOTS __VIDEO_SLOTS__
static VideoSlot g_video_slots[VIDEO_SLOTS];
static unsigned g_video_use;

static VideoSlot *videoSlotFor(const GfxVideoFrame *f)
{
    VideoSlot *match = NULL, *free_slot = NULL, *oldest = &g_video_slots[0];
    for (int i = 0; i < VIDEO_SLOTS; i++) {
        VideoSlot *s = &g_video_slots[i];
        if (f->source && s->source == f->source) { match = s; break; }
        if (!s->has_frame && !free_slot) free_slot = s;
        if (s->used < oldest->used) oldest = s;
    }
    VideoSlot *s = match ? match : free_slot ? free_slot : oldest;
    if (!match) {
        s->w = s->h = 0;
        s->id = 0;
        s->wide = false;
        s->has_frame = false;
        s->source = f->source;
        s->used = 0;
    }
    return s;
}

static bool videoProgram(const char *fragment, VideoProgram *out)
{
    GLuint vs = compile(GL_VERTEX_SHADER, VIDEO_VERTEX_SHADER), fs = compile(GL_FRAGMENT_SHADER, fragment);
    if (!vs || !fs) {
        if (vs) glDeleteShader(vs);
        if (fs) glDeleteShader(fs);
        return false;
    }
    GLuint program = glCreateProgram();
    glAttachShader(program, vs);
    glAttachShader(program, fs);
    glLinkProgram(program);
    glDeleteShader(vs);
    glDeleteShader(fs);
    GLint linked = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    if (!linked) { glDeleteProgram(program); return false; }
    glUseProgram(program);
    glUniform1i(glGetUniformLocation(program, "plane_y"), 2);
    glUniform1i(glGetUniformLocation(program, "plane_uv"), 3);
    *out = (VideoProgram){
        .program = program,
        .matrix = glGetUniformLocation(program, "to_rgb"),
        .offset = glGetUniformLocation(program, "offset"),
        .scale = glGetUniformLocation(program, "scale"),
        .hlg = glGetUniformLocation(program, "hlg"),
        .curve = glGetUniformLocation(program, "curve"),
    };
    return true;
}

static bool videoSetup(void)
{
    if (!videoProgram(VIDEO_FRAGMENT_SHADER, &g_video_sdr))
        return false;
    g_video_program = g_video_sdr.program;
    if (!videoProgram(VIDEO_HDR_FRAGMENT_SHADER, &g_video_hdr))
        g_video_hdr = (VideoProgram){0};
    glGenVertexArrays(1, &g_video_vao);
    glBindVertexArray(g_video_vao);
    glGenBuffers(1, &g_video_vbo);
    glBindBuffer(GL_ARRAY_BUFFER, g_video_vbo);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 4 * sizeof(float), (void *)0);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 4 * sizeof(float), (void *)(2 * sizeof(float)));
    glEnableVertexAttribArray(0);
    glEnableVertexAttribArray(1);
    for (int i = 0; i < VIDEO_SLOTS; i++) {
        glGenTextures(2, g_video_slots[i].tex);
        for (int j = 0; j < 2; j++) {
            glActiveTexture(GL_TEXTURE2 + j);
            glBindTexture(GL_TEXTURE_2D, g_video_slots[i].tex[j]);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        }
    }
    glActiveTexture(GL_TEXTURE0);
    return true;
}

static void videoTeardown(void)
{
    for (int i = 0; i < VIDEO_SLOTS; i++) {
        if (g_video_slots[i].tex[0]) glDeleteTextures(2, g_video_slots[i].tex);
        g_video_slots[i] = (VideoSlot){0};
    }
    if (g_video_vbo) glDeleteBuffers(1, &g_video_vbo);
    if (g_video_vao) glDeleteVertexArrays(1, &g_video_vao);
    if (g_video_sdr.program) glDeleteProgram(g_video_sdr.program);
    if (g_video_hdr.program) glDeleteProgram(g_video_hdr.program);
    g_video_sdr = g_video_hdr = (VideoProgram){0};
    g_video_vbo = g_video_vao = g_video_program = 0;
}

static void videoUpload(VideoSlot *s, const GfxVideoFrame *f)
{
    bool wide = f->plz.wide;
    bool resize = f->width != s->w || f->height != s->h || wide != s->wide;
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_2D, s->tex[0]);
    glPixelStorei(GL_UNPACK_ROW_LENGTH, f->y_pitch);
    if (resize)
        glTexImage2D(GL_TEXTURE_2D, 0, wide ? GL_RG8 : GL_R8, f->width, f->height, 0,
                     wide ? GL_RG : GL_RED, GL_UNSIGNED_BYTE, f->y);
    else
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, f->width, f->height,
                        wide ? GL_RG : GL_RED, GL_UNSIGNED_BYTE, f->y);
    glActiveTexture(GL_TEXTURE3);
    glBindTexture(GL_TEXTURE_2D, s->tex[1]);
    glPixelStorei(GL_UNPACK_ROW_LENGTH, f->uv_pitch / 2);
    if (resize)
        glTexImage2D(GL_TEXTURE_2D, 0, wide ? GL_RGBA8 : GL_RG8, f->width / 2, f->height / 2, 0,
                     wide ? GL_RGBA : GL_RG, GL_UNSIGNED_BYTE, f->uv);
    else
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, f->width / 2, f->height / 2,
                        wide ? GL_RGBA : GL_RG, GL_UNSIGNED_BYTE, f->uv);
    glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    glActiveTexture(GL_TEXTURE0);
    s->w = f->width;
    s->h = f->height;
    s->wide = wide;
    s->id = f->id;
    s->source = f->source;
    s->has_frame = true;
    s->used = ++g_video_use;
}

void gfxDrawVideo(const GfxVideoFrame *frame, float x, float y, float w, float h)
{
    if (!g_video_program || !frame || !frame->y || !frame->uv || frame->width < 2 || frame->height < 2)
        return;
    flush();
    VideoSlot *s = videoSlotFor(frame);
    if (!s->has_frame || frame->id != s->id || frame->width != s->w || frame->height != s->h ||
        frame->plz.wide != s->wide)
        videoUpload(s, frame);
    else
        s->used = ++g_video_use;
    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_2D, s->tex[0]);
    glActiveTexture(GL_TEXTURE3);
    glBindTexture(GL_TEXTURE_2D, s->tex[1]);
    glActiveTexture(GL_TEXTURE0);
    bool hdr = frame->hdr != HDR_NONE && g_video_hdr.program;
    const VideoProgram *vp = hdr ? &g_video_hdr : &g_video_sdr;
    glUseProgram(vp->program);
    if (hdr) {
        HdrParams p = hdrParams((HdrKind)frame->hdr, frame->hdr_peak);
        glUniform1i(vp->hlg, p.kind == HDR_HLG ? 1 : 0);
        glUniform3f(vp->curve, p.source_pq, p.max_lum, p.knee);
    } else {
        static const float BT709[9] = {1, 1, 1, 0, -0.1873f, 1.8556f, 1.5748f, -0.4681f, 0};
        static const float BT601[9] = {1, 1, 1, 0, -0.3441f, 1.772f, 1.402f, -0.7141f, 0};
        glUniformMatrix3fv(vp->matrix, 1, GL_FALSE, frame->bt709 ? BT709 : BT601);
    }
    glUniform1i(glGetUniformLocation(vp->program, "enhanced"), frame->plz.used);
    glUniform1i(glGetUniformLocation(vp->program, "wide"), frame->plz.wide);
    if (frame->plz.used) {
        glUniformMatrix3fv(glGetUniformLocation(vp->program, "opponent"), 1, GL_FALSE, frame->plz.input);
        glUniformMatrix3fv(glGetUniformLocation(vp->program, "linearRGB"), 1, GL_FALSE, frame->plz.linear);
    }
    if (hdr && frame->plz.used) {
        glUniform3f(vp->offset, frame->plz.offset[0]*256/255, frame->plz.offset[1]*256/255, frame->plz.offset[2]*256/255);
        glUniform3f(vp->scale, 255.f/256, 255.f/256, 255.f/256);
    } else if (frame->full_range) {
        glUniform3f(vp->offset, 0.0f, 128.0f / 255.0f, 128.0f / 255.0f);
        // Packed 10-bit samples decode as code / 1020. Full range spans
        // 0..1023, while limited range uses exact multiples of four.
        float scale = frame->plz.wide ? 1020.f / 1023.f : 1.f;
        glUniform3f(vp->scale, scale, scale, scale);
    } else {
        glUniform3f(vp->offset, 16.0f / 255.0f, 128.0f / 255.0f, 128.0f / 255.0f);
        glUniform3f(vp->scale, 255.0f / 219.0f, 255.0f / 224.0f, 255.0f / 224.0f);
    }
    float v[24] = {x, y, 0, 0, x + w, y, 1, 0, x, y + h, 0, 1, x + w, y, 1, 0, x + w, y + h, 1, 1, x, y + h, 0, 1};
    glBindVertexArray(g_video_vao);
    glBindBuffer(GL_ARRAY_BUFFER, g_video_vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(v), v, GL_STREAM_DRAW);
    glDrawArrays(GL_TRIANGLES, 0, 6);
    glUseProgram(g_program);
    glBindVertexArray(g_vao);
    glBindBuffer(GL_ARRAY_BUFFER, g_vbo);
}

'''.replace('__VIDEO_SLOTS__', str(VIDEO_SLOTS))


def prepare_gl(src, edit):
    # Source identity lets the presenter keep one texture pair per active pane.
    edit("gfx.h", "    unsigned id;", "    unsigned id, source;")
    edit("video.c", "    unsigned frame_id;\n    uint8_t *motion;", "    unsigned frame_id, source;\n    uint8_t *motion;")
    edit("video.c", "static int motionEnabled;",
         "static int motionEnabled;\nstatic unsigned g_video_source;")
    edit("video.c", "    pthread_mutex_init(&v->lock, NULL);",
         "    v->source = __atomic_add_fetch(&g_video_source, 1, __ATOMIC_RELAXED);\n"
         "    pthread_mutex_init(&v->lock, NULL);")
    edit("video.c", ".hdr = hdr, .hdr_peak = hdr_peak,",
         ".hdr = hdr, .hdr_peak = hdr_peak, .source = v->source,")
    edit("video.c", "v->mid.id=++v->frame_id;",
         "v->mid.id=++v->frame_id;v->mid.source=v->source;")
    # Every previous texture-format edit was preparation for this section.
    # Replace the complete video GL implementation with the cache.
    path = src / "gfx_gl.c"
    text = path.read_text()
    start = text.index("static VideoProgram g_video_sdr, g_video_hdr;")
    end = text.index("void gfxCopyFrame(const uint32_t *pixels)")
    path.write_text(text[:start] + SECTION + text[end:])
