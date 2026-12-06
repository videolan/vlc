/*****************************************************************************
 * mpeg4video.h: MPEG-4 Part 2 video stream definitions
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * Author: Felix Paul Kühne <fkuehne # videolan.org>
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

#ifndef VLC_MPEG4VIDEO_H
#define VLC_MPEG4VIDEO_H

#define PROFILE_MPEG4_SIMPLE 0

static inline bool mpeg4video_get_profile(const uint8_t *p_buf, size_t i_buf,
                                          int *pi_profile)
{
    for( ; i_buf > 4; p_buf++, i_buf-- )
    {
        if( GetDWBE( p_buf ) == 0x1b0 ) /* visual_object_sequence_start_code */
        {
            *pi_profile = p_buf[4] >> 4; /* profile_and_level_indication */
            return true;
        }
    }
    return false;
}

#endif
