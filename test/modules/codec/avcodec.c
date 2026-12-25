/*****************************************************************************
 * avcodec.c: test of the picture sizes given by the avcodec video decoder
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

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

/* test.h: test_init() and test_log(), libvlc_internal.h: the libvlc object */
#include "../../libvlc/test.h"
#include "../../../lib/libvlc_internal.h"
#include <vlc_common.h>
/* module_exists() */
#include <vlc_modules.h>
/* block_Alloc() */
#include <vlc_block.h>
#include <vlc_es.h>
#include <vlc_picture.h>
/* test_decoder_create() */
#include "../../src/input/decoder.h"

struct size
{
    unsigned width;             /* picture width */
    unsigned height;            /* picture height */
};

struct window
{
    unsigned x;                 /* left offset of the visible part */
    unsigned width;             /* visible width */
    unsigned height;            /* visible height */
};

#define PICTURES 2

static const struct test
{
    const char *name;
    vlc_fourcc_t codec;
    struct size demux;                  /* size known by the demuxer */
    struct window crop;                 /* visible part known by the demuxer */
    struct size pictures[PICTURES];     /* sizes of the BMP pictures */
    struct window expected[PICTURES];   /* visible part of the decoded ones */
} tests[] =
{
    {
        "same size", VLC_CODEC_BMP,
        { 32, 16 }, { 0, 32, 16 },
        { { 32, 16 }, { 32, 16 } },
        { { 0, 32, 16 }, { 0, 32, 16 } },
    },
    {
        "size change", VLC_CODEC_BMP,
        { 32, 16 }, { 0, 32, 16 },
        { { 32, 16 }, { 64, 32 } },
        { { 0, 32, 16 }, { 0, 64, 32 } },
    },
    {
        /* Crop of the container, unknown to the decoder */
        "crop of the demuxer", VLC_CODEC_BMP,
        { 32, 16 }, { 4, 24, 16 },
        { { 32, 16 }, { 32, 16 } },
        { { 4, 24, 16 }, { 4, 24, 16 } },
    },
    {
        "crop of the demuxer, then size change", VLC_CODEC_BMP,
        { 32, 16 }, { 4, 24, 16 },
        { { 32, 16 }, { 64, 32 } },
        { { 4, 24, 16 }, { 0, 64, 32 } },
    },
    {
        "crop of the demuxer, then width change", VLC_CODEC_BMP,
        { 32, 16 }, { 4, 24, 16 },
        { { 32, 16 }, { 64, 16 } },
        { { 4, 24, 16 }, { 0, 64, 16 } },
    },
    {
        "crop of the demuxer, then height change", VLC_CODEC_BMP,
        { 32, 16 }, { 4, 24, 16 },
        { { 32, 16 }, { 32, 32 } },
        { { 4, 24, 16 }, { 0, 32, 32 } },
    },
    {
        /* Coded size bigger than the size of the demuxer */
        "padded pictures", VLC_CODEC_BMP,
        { 32, 16 }, { 0, 32, 16 },
        { { 48, 24 }, { 48, 24 } },
        { { 0, 32, 16 }, { 0, 32, 16 } },
    },
    {
        "padded pictures, then size change", VLC_CODEC_BMP,
        { 32, 16 }, { 0, 32, 16 },
        { { 48, 24 }, { 64, 32 } },
        { { 0, 32, 16 }, { 0, 64, 32 } },
    },
    {
        /* Crop from the packetizer, with the size of NewH264() */
        "crop of the stream", VLC_CODEC_H264,
        { 0, 0 }, { 0, 0, 0 },
        { { 0, 0 }, { 0, 0 } },
        { { 8, 24, 32 }, { 8, 24, 32 } },
    },
};

struct test_run
{
    const struct test *test;
    unsigned pictures;
    int failures;
};

/* Black 24 bits BMP */
static block_t *NewBmp(const struct size *size)
{
    const size_t header = 14 + 40;
    const size_t pitch = (size->width * 3 + 3) & ~(size_t)3;
    const size_t bytes = header + pitch * size->height;

    block_t *block = block_Alloc(bytes);
    assert(block != NULL);

    uint8_t *p = block->p_buffer;
    memset(p, 0, bytes);
    memcpy(p, "BM", 2);
    SetDWLE(&p[2], bytes);
    SetDWLE(&p[10], header);                /* where the pixels start */
    SetDWLE(&p[14], 40);                    /* BITMAPINFOHEADER */
    SetDWLE(&p[18], size->width);
    SetDWLE(&p[22], size->height);
    SetWLE(&p[26], 1);                      /* planes */
    SetWLE(&p[28], 24);                     /* bits per pixel */
    SetDWLE(&p[34], pitch * size->height);
    return block;
}

/* Black 32x32 picture, with 8 pixels cropped on the left by the SPS */
static block_t *NewH264(void)
{
    static const uint8_t h264[] = {
        0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0xc0, 0x0a, 0xdc, 0x97, 0x2f,
        0xc0, 0x44, 0x00, 0x00, 0x03, 0x00, 0x04, 0x00, 0x00, 0x03, 0x00,
        0xc8, 0x3c, 0x48, 0x9e, 0x00, 0x00, 0x00, 0x01, 0x68, 0xce, 0x0f,
        0xc8, 0x00, 0x00, 0x01, 0x65, 0x88, 0x84, 0x3a, 0x26, 0x28, 0x00,
        0x09, 0x02, 0xc9, 0xd7, 0x5e,
    };

    block_t *block = block_Alloc(sizeof(h264));
    assert(block != NULL);
    memcpy(block->p_buffer, h264, sizeof(h264));
    return block;
}

static void OnPicture(void *opaque, const picture_t *pic)
{
    struct test_run *run = opaque;
    const video_format_t *fmt = &pic->format;

    if (run->pictures < PICTURES)
    {
        const struct window *expected = &run->test->expected[run->pictures];

        if (fmt->i_x_offset != expected->x ||
            fmt->i_visible_width != expected->width ||
            fmt->i_visible_height != expected->height)
        {
            test_log("FAIL: %s: picture %u of %ux%u shows %ux%u at %u, "
                     "expected %ux%u at %u\n", run->test->name, run->pictures,
                     fmt->i_width, fmt->i_height,
                     fmt->i_visible_width, fmt->i_visible_height,
                     fmt->i_x_offset,
                     expected->width, expected->height, expected->x);
            run->failures++;
        }
    }
    run->pictures++;
}

static int RunTest(vlc_object_t *parent, const struct test *test)
{
    struct test_run run = { .test = test };

    es_format_t fmt;
    es_format_Init(&fmt, VIDEO_ES, test->codec);
    fmt.video.i_width = test->demux.width;
    fmt.video.i_height = test->demux.height;
    fmt.video.i_x_offset = test->crop.x;
    fmt.video.i_visible_width = test->crop.width;
    fmt.video.i_visible_height = test->crop.height;

    decoder_t *dec = test_decoder_create(parent, &fmt, OnPicture, &run);
    es_format_Clean(&fmt);
    if (dec == NULL)
    {
        test_log("No packetizer or no decoder for %4.4s, skipping...\n",
                 (const char *)&test->codec);
        return 77;
    }

    /* The packetizers keep the last block: send the last picture twice */
    for (unsigned i = 0; i < PICTURES + 1; i++)
    {
        block_t *block = test->codec == VLC_CODEC_H264 ? NewH264() :
                         NewBmp(&test->pictures[__MIN(i, PICTURES - 1)]);
        block->i_pts = block->i_dts = VLC_TICK_0 + i * VLC_TICK_FROM_MS(40);
        test_decoder_process(dec, block);
    }
    test_decoder_process(dec, NULL);
    test_decoder_destroy(dec);

    if (run.pictures < PICTURES)
    {
        test_log("FAIL: %s: %u pictures, expected %u\n", test->name,
                 run.pictures, PICTURES);
        run.failures++;
    }
    return run.failures != 0;
}

int main(void)
{
    test_init();

    libvlc_instance_t *vlc = libvlc_new(test_defaults_nargs, test_defaults_args);
    assert(vlc != NULL);
    vlc_object_t *parent = VLC_OBJECT(vlc->p_libvlc_int);

    if (!module_exists("avcodec"))
    {
        test_log("Module avcodec is required and wasn't found, skipping...\n");
        libvlc_release(vlc);
        return 77;
    }

    /* Only the decoder under test */
    var_Create(parent, "codec", VLC_VAR_STRING);
    var_SetString(parent, "codec", "avcodec,none");

    /* Skipped if a codec is missing */
    int ret = 0;
    for (size_t i = 0; i < ARRAY_SIZE(tests); i++)
    {
        test_log("Testing %s\n", tests[i].name);
        int val = RunTest(parent, &tests[i]);
        if (val != 0 && ret != 1)
            ret = val;
    }

    libvlc_release(vlc);
    return ret;
}
