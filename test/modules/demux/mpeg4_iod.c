/*****************************************************************************
 * mpeg4_iod.c: test of the MPEG-4 SL (sync layer) descriptors and headers
 *****************************************************************************
 * Copyright (C) 2026 VideoLAN and VLC authors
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

#include <vlc_common.h>
#include <vlc_bits.h> /* to write the headers */

#include "../../../modules/demux/mpeg/mpeg4_iod.h"

#include "../../libvlc/test.h"

/* Lengths of the fields of the SL headers, in bits */
struct scenario
{
    const char *name;
    uint8_t timestamp;      /* decoding and composition dates */
    uint8_t ocr;            /* clock reference */
    uint8_t au;             /* length of the access unit */
    uint8_t bitrate;
    uint8_t au_seqnum;      /* number of the access unit */
    uint8_t packet_seqnum;  /* number of the packet */
    bool    valid;
};

static const struct scenario scenarios[] = {
    { "T-DMB (ETSI TS 102 428)",  33, 33,  0,  0,  0,  0, true  },
    { "longest fields",           64, 64, 32, 64, 16, 16, true  },
    { "timestamp too long",      255, 33,  0,  0,  0,  0, false },
    { "clock too long",           33, 65,  0,  0,  0,  0, false },
    { "unit length too long",     33, 33, 33,  0,  0,  0, false },
    { "bitrate too long",         33, 33,  0, 65,  0,  0, false },
    { "unit number too long",     33, 33,  0,  0, 17,  0, false },
    { "packet number too long",   33, 33,  0,  0,  0, 17, false },
};

static od_descriptor_t *read_descriptor(const struct scenario *sc)
{
    const uint16_t seqnums = sc->au_seqnum << 7 | sc->packet_seqnum << 2;
    const uint8_t data[] = {
        0x10, 0x01,                     /* scope and label */
        0x02, 45,                       /* initial object descriptor */
        0x00, 0x4f,
        0xff, 0xff, 0xff, 0xff, 0xff,   /* no profile */
        0x03, 36,                       /* ES descriptor */
        0x00, 0x05, 0x1f,
        0x04, 13,                       /* decoder configuration */
        0x21, 0x11,
        0, 0, 0,                        /* buffer size */
        0, 0, 0, 0, 0, 0, 0, 0,         /* bitrates */
        0x06, 16,                       /* SL configuration */
        0x00,
        USE_ACCESS_UNIT_START_FLAG | USE_ACCESS_UNIT_END_FLAG |
        USE_TIMESTAMPS_FLAG | USE_IDLE_FLAG,
        0x00, 0x01, 0x5f, 0x90,         /* timestamps at 90 kHz */
        0x00, 0x01, 0x5f, 0x90,         /* clock at 90 kHz */
        sc->timestamp, sc->ocr, sc->au, sc->bitrate,
        seqnums >> 8, seqnums & 0xff,
    };
    return IODNew(NULL, sizeof(data), data);
}

static void write_bits(bs_t *s, unsigned count, uint64_t value)
{
    while (count-- > 0)
        bs_write(s, 1, count < 64 ? (value >> count) & 1 : 0);
}

/* Returns the size of the header */
static size_t write_header(const struct scenario *sc,
                           uint8_t *data, size_t size,
                           uint64_t dts, uint64_t pts)
{
    bs_t s;
    bs_write_init(&s, data, size);
    write_bits(&s, 4, 0xe);             /* start, end, clock, not idle */
    write_bits(&s, sc->packet_seqnum, 1);
    write_bits(&s, sc->ocr, dts);
    write_bits(&s, sc->au_seqnum, 1);
    write_bits(&s, 2, 0x3);             /* dts, pts */
    if (sc->bitrate > 0)
        write_bits(&s, 1, 1);
    write_bits(&s, sc->timestamp, dts);
    write_bits(&s, sc->timestamp, pts);
    write_bits(&s, sc->au, size);
    write_bits(&s, sc->bitrate, 1000);
    assert(!bs_error(&s));
    return (bs_pos(&s) + 7) / 8;
}

static void run(const struct scenario *sc)
{
    test_log("%s\n", sc->name);

    od_descriptor_t *od = read_descriptor(sc);
    assert(od != NULL);
    const es_mpeg4_descriptor_t *es = &od->es_descr[0];
    assert(es->b_ok);

    /* 10 and 10.04 seconds */
    uint8_t data[128] = { 0 };
    const size_t size = write_header(sc, data, sizeof(data), 900000, 903600);
    const sl_header_data header = DecodeSLHeader(sizeof(data), data,
                                                 &es->sl_descr);
    if (sc->valid)
    {
        assert(header.i_size == size);
        assert(header.b_au_start && header.b_au_end);
        assert(header.i_dts == VLC_TICK_0 + VLC_TICK_FROM_MS(10000));
        assert(header.i_pts == VLC_TICK_0 + VLC_TICK_FROM_MS(10040));
    }
    else /* the descriptor is not used */
        assert(header.i_size == 0);

    ODFree(od);
}

int main(void)
{
    test_init();

    for (size_t i = 0; i < ARRAY_SIZE(scenarios); i++)
        run(&scenarios[i]);

    return 0;
}
