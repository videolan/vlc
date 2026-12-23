/*****************************************************************************
 * video_output_spu.c: scenarios for the subtitles blended in the pictures
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

/*
 * The core blends the subtitles in the pictures of a display that can't do it,
 * and this display looks for them in the pixels. The modules are mocked by
 * video_output.c: no display server, GPU or font is needed.
 */

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_codec.h>
#include <vlc_filter.h>
#include <vlc_fourcc.h>
#include <vlc_frame.h>
#include <vlc_interface.h>
#include <vlc_player.h>
#include <vlc_subpicture.h>
#include <vlc_vout.h>
#include <vlc_vout_display.h>
#include <vlc_window.h>

#undef NDEBUG /* the checks of this test are assertions */
#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "video_output.h"

#define VIDEO_WIDTH  320
#define VIDEO_HEIGHT 240

/* Lines cropped at the top and at the bottom by the decoder, for "whole" */
#define DECODER_CROP 20

/* White box of the mocked text renderer, for any text */
#define TEXT_WIDTH  100
#define TEXT_HEIGHT 20

/* Empty when the width is 0 */
struct rect
{
    int x;
    int y;
    int width;
    int height;
};

/* What the display got for one picture */
struct observation
{
    unsigned display_width;
    unsigned display_height;
    struct rect visible;   /* visible part of the picture */
    struct rect text;      /* white pixels of the picture */
};

/* Changes of the user. The last step is the first one again. */
struct step
{
    const char *name;
    /* Size of the window */
    unsigned width;
    unsigned height;
    /* Borders cropped from the video */
    struct
    {
        unsigned left;
        unsigned top;
        unsigned right;
        unsigned bottom;
    } crop;
    /* Subtitles margin */
    int margin;
    /* The pixels are this many times as wide, 0 for the source */
    unsigned pixel_width;
};

/* Named fields, for -Wmissing-field-initializers */
#define STEP(step_name, window_width, window_height, ...) \
    { .name = step_name, .width = window_width, .height = window_height, \
      __VA_ARGS__ }

static const struct step steps[] =
{
    STEP("size of the video",      VIDEO_WIDTH,     VIDEO_HEIGHT),
    /* Must follow the same step without the margin */
    STEP("margin",                 VIDEO_WIDTH,     VIDEO_HEIGHT,
         .margin = 30),
    STEP("twice the size",         VIDEO_WIDTH * 2, VIDEO_HEIGHT * 2),
    STEP("bars at top and bottom", VIDEO_WIDTH,     VIDEO_HEIGHT * 2),
    STEP("bars at left and right", VIDEO_WIDTH * 2, VIDEO_HEIGHT),
    STEP("pixels twice as wide",   VIDEO_WIDTH * 2, VIDEO_HEIGHT,
         .pixel_width = 2),
    STEP("cropped at left and right", VIDEO_WIDTH,  VIDEO_HEIGHT,
         .crop = { .left = 40, .right = 80 }),
    /* Replaces a crop, and is removed by the next step */
    STEP("cropped on all sides",   VIDEO_WIDTH,     VIDEO_HEIGHT,
         .crop = { .left = 20, .top = 20, .right = 60, .bottom = 60 }),
    STEP("size of the video again", VIDEO_WIDTH,    VIDEO_HEIGHT),
};

/* A scenario, with the place of the subtitle at each step */
struct mode
{
    const char *name;
    bool opaque;           /* pictures of the decoder */
    bool whole_picture;    /* the display asks for entirely visible ones */
    bool blending;         /* the display blends, and rotates the pictures */
    video_orientation_t orientation; /* pictures of the decoder */
    struct observation observations[ARRAY_SIZE(steps)];
};

static struct mode memory = {
    .name = "pictures in memory",
};

static struct mode opaque = {
    .name = "opaque pictures",
    .opaque = true,
};

static struct mode whole = {
    .name = "opaque pictures, display with its own visible area",
    .opaque = true,
    .whole_picture = true,
};

static struct mode rotated = {
    .name = "opaque pictures to rotate",
    .opaque = true,
    .orientation = ORIENT_ROTATED_90,
};

static struct mode blending = {
    .name = "display rotating and blending itself",
    .blending = true,
    .orientation = ORIENT_ROTATED_180,
};

static struct
{
    vlc_mutex_t lock;
    vlc_cond_t wait;

    const struct mode *mode;
    bool started;          /* the decoder of the scenario is opened */
    bool opaque_seen;      /* the converter got an opaque picture */
    vlc_window_t *window;
    size_t picture_count;  /* pictures prepared with the subtitle */
    size_t missing_count;  /* without it, after the first one with it */
    size_t misplaced_count;/* with it, not in the middle of the video */
    struct observation last;
} ctx = {
    .lock = VLC_STATIC_MUTEX,
    .wait = VLC_STATIC_COND,
};

/* Abort the test if it never happens */
#define WAIT_UNTIL(condition) do { \
    vlc_tick_t deadline_ = vlc_tick_now() + VLC_TICK_FROM_SEC(30); \
    vlc_mutex_lock(&ctx.lock); \
    while (!(condition)) { \
        int timedout_ = vlc_cond_timedwait(&ctx.wait, &ctx.lock, deadline_); \
        assert(timedout_ == 0 && "timed out waiting for: " #condition); \
    } \
    vlc_mutex_unlock(&ctx.lock); \
} while (0)

/* I420 or RGBA */
static void PictureFillBlack(picture_t *pic)
{
    if (pic->format.i_chroma == VLC_CODEC_RGBA)
    {
        memset(pic->p[0].p_pixels, 0, pic->p[0].i_pitch * pic->p[0].i_lines);
        return;
    }
    memset(pic->p[0].p_pixels, 16, pic->p[0].i_pitch * pic->p[0].i_lines);
    memset(pic->p[1].p_pixels, 128, pic->p[1].i_pitch * pic->p[1].i_lines);
    memset(pic->p[2].p_pixels, 128, pic->p[2].i_pitch * pic->p[2].i_lines);
}

/* White pixels, from the luma (I420) or the red (RGBA) */
static struct rect FindText(const picture_t *pic)
{
    const plane_t *plane = &pic->p[0];
    int left = INT_MAX, top = INT_MAX, right = -1, bottom = -1;
    for (int y = 0; pic->i_planes > 0 && y < (int)pic->format.i_height; y++)
    {
        const uint8_t *line = &plane->p_pixels[y * plane->i_pitch];
        for (int x = 0; x < (int)pic->format.i_width; x++)
        {
            if (line[x * plane->i_pixel_pitch] < 200)
                continue;
            left = __MIN(left, x);
            top = __MIN(top, y);
            right = __MAX(right, x);
            bottom = __MAX(bottom, y);
        }
    }

    struct rect text = { .width = 0 };
    if (right >= 0)
    {
        text.x = left;
        text.y = top;
        text.width = right - left + 1;
        text.height = bottom - top + 1;
    }
    return text;
}

/* In the middle of the width of an area, within a pixel */
static bool IsCentered(const struct rect *text, const struct rect *area)
{
    return abs(2 * text->x + text->width - 2 * area->x - area->width) <= 2;
}

/* Decoder: one black picture per frame, in memory or opaque */

void vout_spu_decoder_decode(decoder_t *dec, vlc_frame_t *frame)
{
    if (decoder_UpdateVideoOutput(dec, dec->p_sys) == VLC_SUCCESS)
    {
        picture_t *pic = picture_NewFromFormat(&dec->fmt_out.video);
        if (pic != NULL)
        {
            if (dec->p_sys == NULL)
                PictureFillBlack(pic);
            pic->date = frame->i_pts;
            pic->b_progressive = true;
            decoder_QueueVideo(dec, pic);
        }
    }
    vlc_frame_Release(frame);
}

/* A new playback starts with the decoder */
static void DecoderSetup(decoder_t *dec, const struct mode *mode)
{
    vlc_mutex_lock(&ctx.lock);
    ctx.mode = mode;
    ctx.started = true;
    ctx.opaque_seen = false;
    ctx.picture_count = 0;
    ctx.missing_count = 0;
    ctx.misplaced_count = 0;
    vlc_mutex_unlock(&ctx.lock);

    /* Not the size of the source */
    video_format_Setup(&dec->fmt_out.video, VLC_CODEC_I420,
                       VIDEO_WIDTH, VIDEO_HEIGHT, VIDEO_WIDTH, VIDEO_HEIGHT,
                       1, 1);
    dec->fmt_out.i_codec = VLC_CODEC_I420;
    dec->fmt_out.video.orientation = mode->orientation;
    dec->p_sys = NULL;
    if (mode->opaque)
    {
        struct vlc_decoder_device *device = decoder_GetDecoderDevice(dec);
        assert(device != NULL);
        vlc_video_context *vctx =
            vlc_video_context_Create(device, VLC_VIDEO_CONTEXT_VAAPI, 0, NULL);
        vlc_decoder_device_Release(device);
        assert(vctx != NULL);

        dec->fmt_out.i_codec = dec->fmt_out.video.i_chroma =
            VLC_CODEC_VAAPI_420;
        dec->p_sys = vctx; /* released by the driver */
    }

    if (mode->whole_picture)
    {
        dec->fmt_out.video.i_y_offset = DECODER_CROP;
        dec->fmt_out.video.i_visible_height -= 2 * DECODER_CROP;
    }
}

void vout_spu_decoder_setup_memory(decoder_t *dec)
{
    DecoderSetup(dec, &memory);
}

void vout_spu_decoder_setup_opaque(decoder_t *dec)
{
    DecoderSetup(dec, &opaque);
}

void vout_spu_decoder_setup_whole(decoder_t *dec)
{
    DecoderSetup(dec, &whole);
}

void vout_spu_decoder_setup_rotated(decoder_t *dec)
{
    DecoderSetup(dec, &rotated);
}

void vout_spu_decoder_setup_blending(decoder_t *dec)
{
    DecoderSetup(dec, &blending);
}

/* Converter: black picture, I420 for the display or RGBA for the snapshot */

picture_t *vout_spu_converter_filter(filter_t *filter, picture_t *in)
{
    picture_t *out = filter_NewPicture(filter);
    if (out != NULL)
    {
        PictureFillBlack(out);
        picture_CopyProperties(out, in);
    }

    vlc_mutex_lock(&ctx.lock);
    ctx.opaque_seen = true;
    vlc_mutex_unlock(&ctx.lock);

    picture_Release(in);
    return out;
}

int vout_spu_converter_open(filter_t *filter)
{
    /* The other conversions are left to the real modules */
    if (filter->fmt_in.video.i_chroma != VLC_CODEC_VAAPI_420 ||
        (filter->fmt_out.video.i_chroma != VLC_CODEC_I420 &&
         filter->fmt_out.video.i_chroma != VLC_CODEC_RGBA) ||
        filter->fmt_in.video.i_width != filter->fmt_out.video.i_width ||
        filter->fmt_in.video.i_height != filter->fmt_out.video.i_height)
        return VLC_EGENERIC;

    filter->vctx_out = NULL;
    return VLC_SUCCESS;
}

/* Text renderer: a white box of a fixed size, aligned like a real text */

subpicture_region_t *vout_spu_text_render(filter_t *filter,
                                          const subpicture_region_t *region_in,
                                          const vlc_fourcc_t *chroma_list)
{
    VLC_UNUSED(filter); VLC_UNUSED(chroma_list);

    video_format_t fmt;
    video_format_Init(&fmt, 0);
    video_format_Setup(&fmt, VLC_CODEC_RGBA, TEXT_WIDTH, TEXT_HEIGHT,
                       TEXT_WIDTH, TEXT_HEIGHT, 1, 1);
    subpicture_region_t *region = subpicture_region_New(&fmt);
    if (region == NULL)
        return NULL;

    plane_t *plane = &region->p_picture->p[0];
    memset(plane->p_pixels, 0xff, plane->i_pitch * plane->i_lines);

    region->b_absolute = region_in->b_absolute;
    region->b_in_window = region_in->b_in_window;
    region->i_x = region_in->i_x;
    region->i_y = region_in->i_y;
    region->i_align = region_in->i_align;
    region->i_alpha = region_in->i_alpha;

    /* Text alignment inside the width and height given to the text */
    if (region_in->i_max_width > TEXT_WIDTH)
    {
        const int space = region_in->i_max_width - TEXT_WIDTH;
        if (region_in->text_flags & SUBPICTURE_ALIGN_RIGHT)
            region->i_x += space;
        else if (!(region_in->text_flags & SUBPICTURE_ALIGN_LEFT))
            region->i_x += space / 2;
    }
    if (region_in->i_max_height > TEXT_HEIGHT)
    {
        const int space = region_in->i_max_height - TEXT_HEIGHT;
        if (region_in->text_flags & SUBPICTURE_ALIGN_BOTTOM)
            region->i_y += space;
        else if (!(region_in->text_flags & SUBPICTURE_ALIGN_TOP))
            region->i_y += space / 2;
    }
    return region;
}

/* Window: the test resizes it */

void vout_spu_window_close(vlc_window_t *wnd)
{
    vlc_mutex_lock(&ctx.lock);
    assert(ctx.window == wnd);
    ctx.window = NULL;
    vlc_mutex_unlock(&ctx.lock);
}

void vout_spu_window_setup(vlc_window_t *wnd)
{
    vlc_mutex_lock(&ctx.lock);
    ctx.window = wnd;
    vlc_cond_broadcast(&ctx.wait);
    vlc_mutex_unlock(&ctx.lock);
}

/* Display: looks for the white pixels of the I420 pictures */

void vout_spu_display_prepare(vout_display_t *vd, picture_t *pic,
                              const struct vlc_render_subpicture *subpic)
{
    assert(pic->format.i_chroma == VLC_CODEC_I420);

    struct observation obs = {
        .display_width = vd->cfg->display.width,
        .display_height = vd->cfg->display.height,
        .text = FindText(pic),
    };

    vlc_mutex_lock(&ctx.lock);
    /* vd->fmt doesn't follow the crop of the user */
    video_format_t fmt;
    video_format_ApplyRotation(&fmt, ctx.mode->whole_picture ? vd->fmt
                                                             : vd->source);
    obs.visible.x = fmt.i_x_offset;
    obs.visible.y = fmt.i_y_offset;
    obs.visible.width = fmt.i_visible_width;
    obs.visible.height = fmt.i_visible_height;

    bool has_subtitle = obs.text.width != 0;
    bool misplaced = has_subtitle && !IsCentered(&obs.text, &obs.visible);
    if (ctx.mode->blending)
    {   /* Comes in subpic, and never in the picture of the decoder */
        misplaced = has_subtitle;
        has_subtitle = subpic != NULL;
    }

    if (misplaced)
        ctx.misplaced_count++;
    if (!has_subtitle)
    {
        /* Once displayed, the subtitle is on every picture */
        if (ctx.picture_count > 0)
            ctx.missing_count++;
    }
    else
    {
        ctx.last = obs;
        ctx.picture_count++;
        vlc_cond_broadcast(&ctx.wait);
    }
    vlc_mutex_unlock(&ctx.lock);
}

int vout_spu_display_setup(vout_display_t *vd, video_format_t *fmtp,
                           struct vlc_video_context *vctx)
{
    VLC_UNUSED(vctx);

    vlc_mutex_lock(&ctx.lock);
    const bool whole_picture = ctx.mode->whole_picture;
    const bool blending_display = ctx.mode->blending;
    vlc_mutex_unlock(&ctx.lock);

    fmtp->i_chroma = VLC_CODEC_I420;
    if (blending_display)
    {
        static const vlc_fourcc_t subpicture_chromas[] = { VLC_CODEC_RGBA, 0 };
        vd->info.subpicture_chromas = subpicture_chromas;
        return VLC_SUCCESS;
    }

    video_format_TransformTo(fmtp, ORIENT_NORMAL);
    if (whole_picture)
    {   /* as vmem */
        fmtp->i_x_offset = fmtp->i_y_offset = 0;
        fmtp->i_visible_width = fmtp->i_width;
        fmtp->i_visible_height = fmtp->i_height;
    }
    return VLC_SUCCESS;
}

/*****************************************************************************
 * Checks
 *****************************************************************************/

static unsigned failures = 0;

#define EXPECT(mode, step, cond) do { \
    if (!(cond)) \
    { \
        fprintf(stderr, "FAILED %s / %s: %s\n", (mode)->name, (step)->name, \
                #cond); \
        failures++; \
    } \
} while (0)

static bool SameRect(const struct rect *a, const struct rect *b)
{
    return a->x == b->x && a->y == b->y &&
           a->width == b->width && a->height == b->height;
}

static bool SameObservation(const struct observation *a,
                            const struct observation *b)
{
    return a->display_width == b->display_width &&
           a->display_height == b->display_height &&
           SameRect(&a->visible, &b->visible) && SameRect(&a->text, &b->text);
}

static void PrintObservation(const struct mode *mode, const struct step *step,
                             const struct observation *obs)
{
    fprintf(stderr, "%s / %s: display %ux%u, visible video %dx%d+%d+%d, "
            "subtitle %dx%d+%d+%d\n", mode->name, step->name,
            obs->display_width, obs->display_height,
            obs->visible.width, obs->visible.height,
            obs->visible.x, obs->visible.y,
            obs->text.width, obs->text.height, obs->text.x, obs->text.y);
}

static void CheckObservation(const struct mode *mode, const struct step *step,
                             const struct observation *obs)
{
    const struct rect *visible = &obs->visible;
    const struct rect *text = &obs->text;

    /* The converter scales the crop for whole_picture */
    struct rect expected = { .width = VIDEO_WIDTH, .height = VIDEO_HEIGHT };
    unsigned pixel_width = 1;
    if (!mode->whole_picture)
    {
        expected.x = step->crop.left;
        expected.y = step->crop.top;
        expected.width -= step->crop.left + step->crop.right;
        expected.height -= step->crop.top + step->crop.bottom;
        if (step->pixel_width != 0)
            pixel_width = step->pixel_width;
    }
    if (ORIENT_IS_SWAP(mode->orientation))
    {   /* as video_format_ApplyRotation(), which does not mirror the crop */
        const struct rect source = expected;
        expected.x = source.y;
        expected.y = source.x;
        expected.width = source.height;
        expected.height = source.width;
    }
    EXPECT(mode, step, SameRect(visible, &expected));

    /* The size of the text is in square pixels. The wider ones of the source
     * are the higher ones of a rotated picture. */
    if (ORIENT_IS_SWAP(mode->orientation))
        EXPECT(mode, step, text->width == TEXT_WIDTH * (int)pixel_width);
    else
        EXPECT(mode, step, text->width == TEXT_WIDTH / (int)pixel_width);
    EXPECT(mode, step, text->height == TEXT_HEIGHT);

    /* In the visible part of the video */
    EXPECT(mode, step,
           text->x >= visible->x &&
           text->x + text->width <= visible->x + visible->width);
    EXPECT(mode, step,
           text->y >= visible->y &&
           text->y + text->height <= visible->y + visible->height);

    EXPECT(mode, step, IsCentered(text, visible));
    /* In the bottom quarter, when there is no margin */
    EXPECT(mode, step,
           text->y + step->margin >= visible->y + visible->height * 3 / 4);
}

/*****************************************************************************
 * Scenario runner
 *****************************************************************************/

static void ResizeWindow(unsigned width, unsigned height)
{
    vlc_mutex_lock(&ctx.lock);
    vlc_window_t *window = ctx.window;
    vlc_mutex_unlock(&ctx.lock);
    assert(window != NULL);

    /* Not under our lock: the display takes it with the lock of the vout held */
    vlc_window_ReportSize(window, width, height);
}

/* Change what differs from the previous step, as the user would */
static void ApplyStep(vout_thread_t *vout, const struct step *prev,
                      const struct step *step)
{
    char buf[64];

    /* Before the crop: the display recomputes a crop without end with another
     * aspect ratio */
    if (prev->pixel_width != step->pixel_width)
    {
        buf[0] = '\0';
        if (step->pixel_width != 0)
            snprintf(buf, sizeof (buf), "%u:%u",
                     VIDEO_WIDTH * step->pixel_width, VIDEO_HEIGHT);
        var_SetString(vout, "aspect-ratio", buf);
    }

    if (memcmp(&prev->crop, &step->crop, sizeof (step->crop)) != 0)
    {
        snprintf(buf, sizeof (buf), "%u+%u+%u+%u", step->crop.left,
                 step->crop.top, step->crop.right, step->crop.bottom);
        var_SetString(vout, "crop", buf);
    }

    if (prev->margin != step->margin)
        var_SetInteger(vout, "sub-margin", step->margin);

    /* Last: the vout asks for a new window size on the changes above */
    ResizeWindow(step->width, step->height);
}

/* Wait for some more pictures with the subtitle */
static void WaitForPictures(size_t more)
{
    vlc_mutex_lock(&ctx.lock);
    const size_t count = ctx.picture_count + more;
    vlc_mutex_unlock(&ctx.lock);
    WAIT_UNTIL(ctx.picture_count >= count);
}

/* Wait for a picture prepared for a display of the given size */
static struct observation WaitForDisplaySize(unsigned width, unsigned height)
{
    WAIT_UNTIL(ctx.picture_count > 0 &&
               ctx.last.display_width == width &&
               ctx.last.display_height == height);

    vlc_mutex_lock(&ctx.lock);
    struct observation obs = ctx.last;
    vlc_mutex_unlock(&ctx.lock);
    return obs;
}

/* Wait until the place of the subtitle doesn't change any more */
static struct observation WaitForSettledPlace(unsigned width, unsigned height)
{
    WaitForPictures(2);
    struct observation obs = WaitForDisplaySize(width, height);
    for (unsigned tries = 0; tries < 100; tries++)
    {
        WaitForPictures(3);
        struct observation next = WaitForDisplaySize(width, height);
        if (SameObservation(&obs, &next))
            return next;
        obs = next;
    }
    fprintf(stderr, "FAILED the subtitle never settles for %ux%u\n",
            width, height);
    failures++;
    return obs;
}

/* The snapshot has the subtitle, as the picture displayed meanwhile */
static void CheckSnapshot(vout_thread_t *vout, const struct mode *mode,
                          const struct step *step,
                          const struct observation *obs)
{
    picture_t *snapshot;
    int ret = vout_GetSnapshot(vout, NULL, &snapshot, NULL, NULL,
                               VLC_TICK_FROM_SEC(30));
    assert(ret == VLC_SUCCESS);

    const struct rect text = FindText(snapshot);
    const struct rect visible = {
        .x = snapshot->format.i_x_offset,
        .y = snapshot->format.i_y_offset,
        .width = snapshot->format.i_visible_width,
        .height = snapshot->format.i_visible_height,
    };
    /* As the ones of the decoder */
    const bool square_pixels = snapshot->format.i_sar_num != 0 &&
        snapshot->format.i_sar_num == snapshot->format.i_sar_den;
    picture_Release(snapshot);

    EXPECT(mode, step, square_pixels);
    if (mode->orientation != ORIENT_NORMAL)
        /* The core can't blend in a picture to rotate */
        EXPECT(mode, step, text.width == 0);
    else
    {
        EXPECT(mode, step, text.width != 0);
        EXPECT(mode, step, IsCentered(&text, &visible));
        /* The snapshot is the picture of the source */
        if (!mode->whole_picture)
            EXPECT(mode, step, SameRect(&text, &obs->text));
    }

    /* Until the picture of the snapshot is displayed */
    WaitForPictures(1);
}

/* Small pictures (the decoder has its own) and a long buffer: a late input
 * flushes the subtitle */
const char vout_spu_source[] =
    "mock://video_track_count=1;length=100000000000;"
    "video_frame_rate=250;video_width=16;video_height=16;pts_delay=1000000";

/* One subtitle for the whole playback: every picture has it */
const char vout_spu_subtitles[] =
    "data:application/x-subrip,"
    "1%0A"
    "00:00:00,000 --> 01:00:00,000%0A"
    "subtitle%0A%0A";

static vout_thread_t *HoldVout(vlc_player_t *player)
{
    /* The vout is there once the subtitle of this playback is displayed */
    WAIT_UNTIL(ctx.started && ctx.picture_count > 0);

    vlc_player_Lock(player);
    vout_thread_t *vout = vlc_player_vout_Hold(player);
    vlc_player_Unlock(player);
    assert(vout != NULL);
    return vout;
}

/* Follow a playback and fill the observation of each step */
static void RunMode(vlc_player_t *player, struct mode *mode)
{
    vout_thread_t *vout = HoldVout(player);

    for (size_t i = 0; i < ARRAY_SIZE(steps); i++)
    {
        const struct step *step = &steps[i];

        ApplyStep(vout, &steps[i > 0 ? i - 1 : 0], step);
        struct observation obs = WaitForSettledPlace(step->width, step->height);
        PrintObservation(mode, step, &obs);
        CheckObservation(mode, step, &obs);

        /* The margin moves the subtitle up */
        if (step->margin != 0 && i > 0)
        {
            struct rect moved = mode->observations[i - 1].text;
            moved.y -= step->margin;
            EXPECT(mode, step, SameRect(&obs.text, &moved));
        }

        CheckSnapshot(vout, mode, step, &obs);

        /* The subtitle does not move while nothing changes */
        WaitForPictures(5);
        struct observation later =
            WaitForDisplaySize(step->width, step->height);
        EXPECT(mode, step, SameObservation(&obs, &later));

        /* The size of the window doesn't matter: it's blended in the picture */
        if (memcmp(&step->crop, &steps[0].crop, sizeof (step->crop)) == 0 &&
            step->margin == steps[0].margin &&
            step->pixel_width == steps[0].pixel_width)
            EXPECT(mode, step,
                   i == 0 || SameRect(&obs.text, &mode->observations[0].text));

        /* Every picture since the previous step had it, at the right place */
        vlc_mutex_lock(&ctx.lock);
        const size_t missing = ctx.missing_count;
        const size_t misplaced = ctx.misplaced_count;
        ctx.missing_count = 0;
        ctx.misplaced_count = 0;
        vlc_mutex_unlock(&ctx.lock);
        EXPECT(mode, step, missing == 0);
        EXPECT(mode, step, misplaced == 0);

        mode->observations[i] = obs;
    }

    vout_Release(vout);

    vlc_mutex_lock(&ctx.lock);
    ctx.started = false; /* until the decoder of the next scenario */
    const bool opaque_seen = ctx.opaque_seen;
    vlc_mutex_unlock(&ctx.lock);
    EXPECT(mode, &steps[0], opaque_seen == mode->opaque);

    if (failures != 0)
        fprintf(stderr, "%u check(s) failed\n", failures);
    assert(failures == 0);
}

void vout_spu_run_memory(vlc_player_t *player)
{
    RunMode(player, &memory);
}

/* Must follow vout_spu_run_memory() */
void vout_spu_run_opaque(vlc_player_t *player)
{
    RunMode(player, &opaque);

    /* Same place whatever the pictures of the decoder */
    for (size_t i = 0; i < ARRAY_SIZE(steps); i++)
        EXPECT(&opaque, &steps[i],
               SameRect(&memory.observations[i].text,
                        &opaque.observations[i].text));
    assert(failures == 0);
}

/* Must follow vout_spu_run_memory() */
void vout_spu_run_whole(vlc_player_t *player)
{
    RunMode(player, &whole);

    /* The crop is scaled: the subtitle only moves with the margin */
    for (size_t i = 0; i < ARRAY_SIZE(steps); i++)
    {
        struct rect expected = memory.observations[0].text;
        expected.y -= steps[i].margin;
        EXPECT(&whole, &steps[i],
               SameRect(&whole.observations[i].text, &expected));
    }
    assert(failures == 0);
}

void vout_spu_run_rotated(vlc_player_t *player)
{
    RunMode(player, &rotated);
}

/* The display also blends during a snapshot, and nothing is drawn in the
 * pictures of the decoder */
void vout_spu_run_blending(vlc_player_t *player)
{
    vout_thread_t *vout = HoldVout(player);

    for (unsigned i = 0; i < 5; i++)
        CheckSnapshot(vout, &blending, &steps[0], NULL);
    vout_Release(vout);

    vlc_mutex_lock(&ctx.lock);
    EXPECT(&blending, &steps[0], ctx.missing_count == 0);
    EXPECT(&blending, &steps[0], ctx.misplaced_count == 0);
    vlc_mutex_unlock(&ctx.lock);
    assert(failures == 0);
}
