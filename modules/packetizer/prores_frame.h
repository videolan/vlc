/*****************************************************************************
 * prores_frame.h: ProRes frame header parser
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
#ifndef VLC_PRORES_FRAME_H
#define VLC_PRORES_FRAME_H

#include <vlc_common.h>
#include <vlc_es.h>

struct prores_frame_header
{
    uint16_t width;
    uint16_t height;
    enum
    {
        PRORES_CHROMA_422 = 2,
        PRORES_CHROMA_444 = 3,
    } chroma_format;
    enum
    {
        PRORES_PROGRESSIVE = 0,
        PRORES_INTERLACED_TFF = 1,
        PRORES_INTERLACED_BFF = 2,
    } interlace_mode;
    uint8_t color_primaries;
    uint8_t transfer_characteristic;
    uint8_t matrix_coefficients;
};

bool prores_parse_frame_header(const uint8_t *p, size_t sz,
                               struct prores_frame_header *h);

void prores_get_colorimetry(const struct prores_frame_header *h,
                            video_color_primaries_t *p_primaries,
                            video_transfer_func_t *p_transfer,
                            video_color_space_t *p_colorspace,
                            video_color_range_t *p_full_range);

#endif
