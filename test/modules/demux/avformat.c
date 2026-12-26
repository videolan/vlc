/*****************************************************************************
 * avformat.c: test of the PCR and track selection of the avformat demuxer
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

/* test.h: test_init() and test_log() */
#include "../../libvlc/test.h"
#include "../../../lib/libvlc_internal.h"
#include <vlc_common.h>
#include <vlc_demux.h>
#include <vlc_es_out.h>
/* module_exists() */
#include <vlc_modules.h>
#include <vlc_stream.h>

/* A Matroska file with raw audio and video tracks, one packet every 100 ms for
 * both, stored by blocks of 2 seconds: all the audio, then all the video. */
#define PACKET_MS   100
#define BLOCK_MS    2000

struct file
{
    uint8_t data[128 * 1024];
    size_t size;
};

static void PutBytes(struct file *file, const void *data, size_t size)
{
    assert(file->size + size <= sizeof(file->data));
    memcpy(&file->data[file->size], data, size);
    file->size += size;
}

static void PutId(struct file *file, uint32_t id)
{
    uint8_t buf[4];
    SetDWBE(buf, id);
    size_t skip = 0;
    while (buf[skip] == 0)
        skip++;
    PutBytes(file, &buf[skip], 4 - skip);
}

/* Start an element, return where its size goes */
static size_t Open(struct file *file, uint32_t id)
{
    PutId(file, id);
    PutBytes(file, "\x10\0\0\0", 4);     /* size on 4 bytes */
    return file->size;
}

static void Close(struct file *file, size_t start)
{
    SetDWBE(&file->data[start - 4], 0x10000000 | (file->size - start));
}

static void PutData(struct file *file, uint32_t id, const void *data, size_t size)
{
    size_t start = Open(file, id);
    PutBytes(file, data, size);
    Close(file, start);
}

static void PutUint(struct file *file, uint32_t id, uint32_t value)
{
    uint8_t buf[4];
    SetDWBE(buf, value);
    PutData(file, id, buf, sizeof(buf));
}

static void PutPacket(struct file *file, unsigned track, unsigned time)
{
    /* 100 ms of 8 bits audio at 8 kHz, or a 16x16 I420 picture */
    uint8_t block[4 + 800] = { 0x80 | track };
    SetWBE(&block[1], time);
    block[3] = 0x80;                    /* key frame */
    PutData(file, 0xA3, block, 4 + (track == 1 ? 800 : 384));
}

/* The durations are in ms, 0 for an empty track or no subtitle */
static void BuildMkv(struct file *file, unsigned audio_ms, unsigned video_ms,
                     unsigned subtitle_ms)
{
    file->size = 0;

    size_t ebml = Open(file, 0x1A45DFA3);
    PutData(file, 0x4282, "matroska", 8); /* DocType */
    PutUint(file, 0x4287, 2);            /* DocTypeVersion */
    PutUint(file, 0x4285, 2);            /* DocTypeReadVersion */
    Close(file, ebml);

    size_t segment = Open(file, 0x18538067);
    size_t info = Open(file, 0x1549A966);
    PutUint(file, 0x2AD7B1, 1000000);    /* TimestampScale: 1 ms */
    Close(file, info);

    size_t tracks = Open(file, 0x1654AE6B);
    size_t entry = Open(file, 0xAE);
    PutUint(file, 0xD7, 1);              /* TrackNumber */
    PutUint(file, 0x73C5, 1);            /* TrackUID */
    PutUint(file, 0x83, 2);              /* TrackType: audio */
    PutData(file, 0x86, "A_PCM/INT/LIT", 13);
    size_t audio = Open(file, 0xE1);
    PutData(file, 0xB5, "\x45\xFA\0\0", 4); /* SamplingFrequency: 8000.0 */
    PutUint(file, 0x9F, 1);              /* Channels */
    PutUint(file, 0x6264, 8);            /* BitDepth */
    Close(file, audio);
    Close(file, entry);

    entry = Open(file, 0xAE);
    PutUint(file, 0xD7, 2);              /* TrackNumber */
    PutUint(file, 0x73C5, 2);            /* TrackUID */
    PutUint(file, 0x83, 1);              /* TrackType: video */
    PutUint(file, 0x23E383, PACKET_MS * 1000000); /* DefaultDuration */
    PutData(file, 0x86, "V_UNCOMPRESSED", 14);
    size_t video = Open(file, 0xE0);
    PutUint(file, 0xB0, 16);             /* PixelWidth */
    PutUint(file, 0xBA, 16);             /* PixelHeight */
    PutData(file, 0x2EB524, "I420", 4);  /* UncompressedFourCC */
    Close(file, video);
    Close(file, entry);

    if (subtitle_ms != 0)
    {
        entry = Open(file, 0xAE);
        PutUint(file, 0xD7, 3);          /* TrackNumber */
        PutUint(file, 0x73C5, 3);        /* TrackUID */
        PutUint(file, 0x83, 17);         /* TrackType: subtitle */
        PutData(file, 0x86, "S_TEXT/UTF8", 11);
        Close(file, entry);
    }
    Close(file, tracks);

    size_t cluster = Open(file, 0x1F43B675);
    PutUint(file, 0xE7, 0);
    for (unsigned start = 0; start < __MAX(audio_ms, video_ms); start += BLOCK_MS)
        for (unsigned track = 1; track <= 2; track++)
        {
            unsigned end = __MIN(start + BLOCK_MS, track == 1 ? audio_ms : video_ms);
            for (unsigned time = start; time < end; time += PACKET_MS)
                PutPacket(file, track, time);
            /* The subtitle is before the first picture */
            if (subtitle_ms != 0 && start == 0 && track == 1)
            {
                uint8_t block[] = { 0x83, 0, 0, 0x80, 'V', 'L', 'C' };
                SetWBE(&block[1], subtitle_ms);
                PutData(file, 0xA3, block, sizeof(block));
            }
        }
    Close(file, cluster);
    Close(file, segment);
}

static void Put16(struct file *file, uint16_t value)
{
    uint8_t buf[2];
    SetWBE(buf, value);
    PutBytes(file, buf, sizeof(buf));
}

static void Put32(struct file *file, uint32_t value)
{
    uint8_t buf[4];
    SetDWBE(buf, value);
    PutBytes(file, buf, sizeof(buf));
}

/* A multirate RealMedia file: the video track is declared for two bitrates, but
 * the file only has the packets of the second one. */
#define RM_PACKETS 20

static void BuildRm(struct file *file)
{
    file->size = 0;

    PutBytes(file, ".RMF", 4);
    Put32(file, 18);
    PutBytes(file, "\0\0\0\0\0\0\0\0\0\4", 10);

    PutBytes(file, "PROP", 4);
    Put32(file, 50);
    Put16(file, 0);                     /* version */
    for (unsigned i = 0; i < 5; i++)
        Put32(file, 0);                 /* bitrates, packets */
    Put32(file, RM_PACKETS * PACKET_MS); /* duration */
    for (unsigned i = 0; i < 3; i++)
        Put32(file, 0);                 /* preroll, index and data offsets */
    Put16(file, 1);                     /* streams */
    Put16(file, 0);                     /* flags */

    static const char mime[] = "video/x-pn-multirate-realvideo";
    const size_t codec_size = 26 + 8;
    const size_t multi_size = 4 + 2 + 4 * 2 + 2 + 2 * (4 + codec_size);
    PutBytes(file, "MDPR", 4);
    Put32(file, 10 + 2 + 7 * 4 + 1 + 1 + strlen(mime) + 4 + multi_size);
    Put16(file, 0);                     /* version */
    Put16(file, 0);                     /* stream number */
    for (unsigned i = 0; i < 6; i++)
        Put32(file, 0);                 /* bitrates, packet sizes, times */
    Put32(file, RM_PACKETS * PACKET_MS); /* duration */
    PutBytes(file, "", 1);              /* no name */
    PutBytes(file, &(uint8_t){ strlen(mime) }, 1);
    PutBytes(file, mime, strlen(mime));
    Put32(file, multi_size);
    PutBytes(file, "MLTI", 4);
    Put16(file, 4);                     /* 2 rules for each bitrate */
    for (unsigned i = 0; i < 4; i++)
        Put16(file, i / 2);
    Put16(file, 2);                     /* bitrates */
    for (unsigned i = 0; i < 2; i++)
    {
        Put32(file, codec_size);
        Put32(file, codec_size);
        PutBytes(file, "VIDORV20", 8);
        Put16(file, 64);                /* width */
        Put16(file, 64);                /* height */
        Put16(file, 12);
        Put32(file, 0);
        Put32(file, (1000 / PACKET_MS) << 16); /* frame rate */
        PutBytes(file, "\0\0\0\0\x20\x10\0\0", 8);
    }

    PutBytes(file, "DATA", 4);
    Put32(file, 18 + RM_PACKETS * (12 + 2 + 16));
    Put16(file, 0);                     /* version */
    Put32(file, RM_PACKETS);
    Put32(file, 0);                     /* no next data */
    for (unsigned i = 0; i < RM_PACKETS; i++)
    {
        uint8_t payload[2 + 16] = { 0x40, i }; /* a whole frame */
        Put16(file, 0);                 /* version */
        Put16(file, 12 + sizeof(payload));
        Put16(file, 0);                 /* stream number */
        Put32(file, i * PACKET_MS);
        PutBytes(file, (uint8_t[]){ 4, 2 }, 2); /* second bitrate, key frame */
        PutBytes(file, payload, sizeof(payload));
    }
}

/* An FLV file with a composition time of 80 ms, as with B-frames: the first DTS
 * is before the start time of the file. The audio starts after 1 second. */
#define FLV_PICTURES    30
#define FLV_AUDIO       10

static void PutFlvTag(struct file *file, uint8_t type, unsigned time,
                      const void *header, size_t header_size,
                      const void *data, size_t size)
{
    size_t start = file->size;
    PutBytes(file, &type, 1);
    PutBytes(file, &(uint8_t){ 0 }, 1);
    Put16(file, header_size + size);
    PutBytes(file, &(uint8_t){ 0 }, 1);
    Put16(file, time);
    Put32(file, 0);                     /* high byte of the time, stream ID */
    PutBytes(file, header, header_size);
    PutBytes(file, data, size);
    Put32(file, file->size - start);
}

static void BuildFlv(struct file *file)
{
    static const uint8_t avcc[] = {
        0x01, 0x4d, 0x00, 0x1e, 0xff,
        0xe1, 0x00, 0x07, 0x67, 0x4d, 0x00, 0x1e, 0xda, 0x10, 0x99, /* SPS */
        0x01, 0x00, 0x04, 0x68, 0xce, 0x38, 0x80,                   /* PPS */
    };
    static const uint8_t samples[2 * 1100];

    file->size = 0;
    PutBytes(file, "FLV\x01\x05\0\0\0\x09\0\0\0\0", 13); /* audio and video */
    PutFlvTag(file, 9, 0, "\x17\0\0\0\0", 5, avcc, sizeof(avcc));
    for (unsigned i = 0; i < FLV_PICTURES; i++)
    {
        /* Not decoded: only the type of the NAL is right */
        const uint8_t nal[] = { 0, 0, 0, 5, i == 0 ? 0x65 : 0x41,
                                0x88, 0x88, 0x88, 0x88 };
        PutFlvTag(file, 9, i * PACKET_MS,
                  i == 0 ? "\x17\1\0\0\x50" : "\x27\1\0\0\x50", 5,
                  nal, sizeof(nal));
        if (i >= FLV_AUDIO)             /* 100 ms of 16 bits PCM at 11 kHz */
            PutFlvTag(file, 8, i * PACKET_MS, "\x36", 1,
                      samples, sizeof(samples));
    }
}

struct es_out_id_t
{
    es_format_t fmt;
    unsigned packets;
};

struct output
{
    es_out_t out;
    es_out_id_t ids[3];
    unsigned count;
    vlc_tick_t start;       /* target of the seek */
    vlc_tick_t pcr;
    vlc_tick_t delay;       /* between the PCR and the last packet */
    int failures;
};

static es_out_id_t *Add(es_out_t *out, input_source_t *in,
                        const es_format_t *fmt)
{
    (void) in;
    struct output *output = container_of(out, struct output, out);
    assert(output->count < ARRAY_SIZE(output->ids));
    es_out_id_t *id = &output->ids[output->count++];
    es_format_Copy(&id->fmt, fmt);
    return id;
}

static int Send(es_out_t *out, es_out_id_t *id, block_t *block)
{
    struct output *output = container_of(out, struct output, out);
    if (block->i_dts < output->start)
    {
        /* Decoded but not shown */
        block_Release(block);
        return VLC_SUCCESS;
    }

    if (output->pcr == VLC_TICK_INVALID)
    {
        test_log("FAIL: packet without a PCR\n");
        output->failures++;
    }
    else if (block->i_dts < output->pcr)
    {
        test_log("FAIL: %s packet %u is %"PRId64" ms late\n",
                 id->fmt.i_cat == VIDEO_ES ? "video" : "audio", id->packets,
                 MS_FROM_VLC_TICK(output->pcr - block->i_dts));
        output->failures++;
    }
    output->delay = block->i_dts - output->pcr;
    id->packets++;
    block_Release(block);
    return VLC_SUCCESS;
}

static void Delete(es_out_t *out, es_out_id_t *id)
{
    (void) out;
    es_format_Clean(&id->fmt);
}

static int Control(es_out_t *out, input_source_t *in, int query, va_list args)
{
    (void) in;
    struct output *output = container_of(out, struct output, out);

    switch (query)
    {
        case ES_OUT_GET_ES_STATE:
            (void) va_arg(args, es_out_id_t *);
            *va_arg(args, bool *) = true;
            break;
        case ES_OUT_SET_PCR:
            output->pcr = va_arg(args, vlc_tick_t);
            if (output->pcr == VLC_TICK_INVALID)
            {
                test_log("FAIL: invalid PCR\n");
                output->failures++;
            }
            break;
        case ES_OUT_IS_EMPTY:
            *va_arg(args, bool *) = true;
            break;
        default:
            break;
    }
    return VLC_SUCCESS;
}

static void Destroy(es_out_t *out)
{
    (void) out;
}

static const struct es_out_callbacks cbs = {
    .add = Add, .send = Send, .del = Delete, .control = Control,
    .destroy = Destroy,
};

static demux_t *OpenFile(libvlc_instance_t *vlc, const struct file *file,
                         struct output *output, bool live)
{
    vlc_object_t *obj = VLC_OBJECT(vlc->p_libvlc_int);
    stream_t *stream;
    if (live)
    {
        vlc_stream_fifo_t *fifo = vlc_stream_fifo_New(obj, &stream);
        assert(fifo != NULL);
        ssize_t written = vlc_stream_fifo_Write(fifo, file->data, file->size);
        assert(written == (ssize_t)file->size);
        vlc_stream_fifo_Close(fifo);
    }
    else
        stream = vlc_stream_MemoryNew(obj, (uint8_t *)file->data, file->size,
                                      true);
    assert(stream != NULL);

    demux_t *demux = demux_New(obj, "avformat", "vlc://nop", stream,
                               &output->out);
    assert(demux != NULL);
    assert(output->count >= 2);
    return demux;
}

static void CloseFile(struct output *output, demux_t *demux)
{
    demux_Delete(demux);
    /* avformat leaves its tracks to the es_out */
    for (unsigned i = 0; i < output->count; i++)
        es_format_Clean(&output->ids[i].fmt);
}

static const struct demux_test
{
    unsigned audio_ms;      /* duration of the audio */
    unsigned video_ms;      /* duration of the video */
    unsigned subtitle_ms;   /* time of the only subtitle */
    unsigned seek_ms;       /* target of the seek */
    bool live;              /* the stream cannot seek */
    bool held;              /* the PCR waits for a track until the end */
} tests[] =
{
    { .audio_ms = 8000, .video_ms = 8000 },
    { .audio_ms = 8000, .video_ms = 8000, .subtitle_ms = 8000 },
    { .audio_ms = 8000 },
    { .audio_ms = 2000, .held = true },
    { .audio_ms = 2000, .live = true },
    /* Between two packets, after the end of the audio */
    { .audio_ms = 2000, .video_ms = 8000, .seek_ms = 3050, .held = true },
};

static int Demux(libvlc_instance_t *vlc, const struct demux_test *test)
{
    struct output output = { .out = { &cbs }, .pcr = VLC_TICK_INVALID };
    static struct file file;
    BuildMkv(&file, test->audio_ms, test->video_ms, test->subtitle_ms);
    test_log("%u ms of audio and %u ms of video, subtitle at %u ms, from %u ms%s\n",
             test->audio_ms, test->video_ms, test->subtitle_ms, test->seek_ms,
             test->live ? ", live" : "");

    demux_t *demux = OpenFile(vlc, &file, &output, test->live);
    if (test->seek_ms != 0)
    {
        int ret = demux_SetTime(demux, VLC_TICK_FROM_MS(test->seek_ms), true);
        assert(ret == VLC_SUCCESS);
        output.start = VLC_TICK_0 + VLC_TICK_FROM_MS(test->seek_ms);
    }
    while (demux_Demux(demux) == VLC_DEMUXER_SUCCESS);

    for (unsigned i = 0; i < output.count; i++)
    {
        const es_out_id_t *id = &output.ids[i];
        if (id->fmt.i_cat == SPU_ES)
            continue;
        unsigned duration = id->fmt.i_cat == VIDEO_ES ? test->video_ms
                                                      : test->audio_ms;
        unsigned expected = duration > test->seek_ms ?
                            (duration - test->seek_ms) / PACKET_MS : 0;
        if (id->packets != expected)
        {
            test_log("FAIL: %u packets, expected %u\n", id->packets, expected);
            output.failures++;
        }
    }

    if (!test->held && output.delay > VLC_TICK_FROM_MS(PACKET_MS))
    {
        test_log("FAIL: the PCR is %"PRId64" ms before the last packet\n",
                 MS_FROM_VLC_TICK(output.delay));
        output.failures++;
    }

    /* The PCR goes to the end, even with a track that never starts */
    if (output.pcr < VLC_TICK_0 +
                     VLC_TICK_FROM_MS(__MAX(test->audio_ms, test->video_ms) - PACKET_MS))
    {
        test_log("FAIL: the PCR stops at %"PRId64" ms\n",
                 MS_FROM_VLC_TICK(output.pcr));
        output.failures++;
    }

    CloseFile(&output, demux);
    return output.failures;
}

/* A fast seek to the start, with negative timestamps */
static int DemuxNegative(libvlc_instance_t *vlc)
{
    struct output output = { .out = { &cbs }, .start = VLC_TICK_0,
                             .pcr = VLC_TICK_INVALID };
    static struct file file;
    BuildFlv(&file);
    test_log("negative timestamps\n");

    demux_t *demux = OpenFile(vlc, &file, &output, false);
    int ret = demux_SetTime(demux, VLC_TICK_0, false);
    assert(ret == VLC_SUCCESS);
    while (demux_Demux(demux) == VLC_DEMUXER_SUCCESS);

    if (output.pcr == VLC_TICK_INVALID)
    {
        test_log("FAIL: no PCR\n");
        output.failures++;
    }

    CloseFile(&output, demux);
    return output.failures;
}

/* The track with the packets has to be the one selected by default */
static int DemuxMultirate(libvlc_instance_t *vlc)
{
    struct output output = { .out = { &cbs }, .pcr = VLC_TICK_INVALID };
    static struct file file;
    BuildRm(&file);
    test_log("multirate RealMedia\n");

    demux_t *demux = OpenFile(vlc, &file, &output, false);
    while (demux_Demux(demux) == VLC_DEMUXER_SUCCESS);

    const es_out_id_t *selected = &output.ids[0];
    if (output.ids[1].fmt.i_priority > selected->fmt.i_priority)
        selected = &output.ids[1];
    if (output.ids[0].packets + output.ids[1].packets != RM_PACKETS)
    {
        test_log("FAIL: %u and %u packets\n", output.ids[0].packets,
                 output.ids[1].packets);
        output.failures++;
    }
    if (selected->packets == 0)
    {
        test_log("FAIL: the selected track is empty\n");
        output.failures++;
    }

    CloseFile(&output, demux);
    return output.failures;
}

int main(void)
{
    test_init();

    const char *args[] = { "-v" };
    libvlc_instance_t *vlc = libvlc_new(ARRAY_SIZE(args), args);
    assert(vlc != NULL);

    if (!module_exists("avformat"))
    {
        test_log("avformat is required, skipping...\n");
        libvlc_release(vlc);
        return 77;
    }

    int failures = 0;
    for (size_t i = 0; i < ARRAY_SIZE(tests); i++)
        failures += Demux(vlc, &tests[i]);
    failures += DemuxNegative(vlc);
    failures += DemuxMultirate(vlc);

    libvlc_release(vlc);
    return failures != 0;
}
