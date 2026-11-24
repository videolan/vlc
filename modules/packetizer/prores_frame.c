/*****************************************************************************
 * prores_frame.c: ProRes frame header parser
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan.org>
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
#include <vlc_es.h>

#include "prores_frame.h"
#include "iso_color_tables.h"

#define PRORES_PREAMBLE_SIZE 8
#define PRORES_HEADER_MIN_SIZE 20

bool prores_parse_frame_header(const uint8_t *p, size_t sz,
                               struct prores_frame_header *h)
{
    if (sz < PRORES_PREAMBLE_SIZE + PRORES_HEADER_MIN_SIZE ||
        memcmp(&p[4], "icpf", 4))
        return false;

    const uint32_t frame_size = GetDWBE(p);
    p += PRORES_PREAMBLE_SIZE;
    sz -= PRORES_PREAMBLE_SIZE;

    const uint16_t header_size = GetWBE(p);
    if (header_size < PRORES_HEADER_MIN_SIZE || header_size > sz ||
        frame_size < PRORES_PREAMBLE_SIZE + header_size)
        return false;

    const uint8_t chroma_format = p[12] >> 6;
    const uint8_t interlace_mode = (p[12] >> 2) & 0x3;
    if ((chroma_format != PRORES_CHROMA_422 &&
         chroma_format != PRORES_CHROMA_444) ||
        interlace_mode > PRORES_INTERLACED_BFF)
        return false;

    h->width = GetWBE(&p[8]);
    h->height = GetWBE(&p[10]);
    h->chroma_format = chroma_format;
    h->interlace_mode = interlace_mode;
    h->color_primaries = p[14];
    h->transfer_characteristic = p[15];
    h->matrix_coefficients = p[16];

    return h->width && h->height;
}

void prores_get_colorimetry(const struct prores_frame_header *h,
                            video_color_primaries_t *p_primaries,
                            video_transfer_func_t *p_transfer,
                            video_color_space_t *p_colorspace,
                            video_color_range_t *p_full_range)
{
    *p_primaries = iso_23001_8_cp_to_vlc_primaries(h->color_primaries);
    *p_transfer = iso_23001_8_tc_to_vlc_xfer(h->transfer_characteristic);
    *p_colorspace = iso_23001_8_mc_to_vlc_coeffs(h->matrix_coefficients);
    *p_full_range = COLOR_RANGE_LIMITED;
}
