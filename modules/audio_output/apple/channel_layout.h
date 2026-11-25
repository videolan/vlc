/*****************************************************************************
 * channel_layout.h: Common Channel Layout code for iOS and macOS
 *****************************************************************************
 * Copyright (C) 2024 VLC authors and VideoLAN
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

typedef struct AudioChannelLayout AudioChannelLayout;

int
channel_layout_MapFromVLC(audio_output_t *p_aout, const audio_sample_format_t *fmt,
                          AudioChannelLayout **inlayoutp, size_t *inlayout_size);

vlc_channel_mask
AudioChannelLabelToVlcChan(AudioChannelLabel chan, bool swap_rear_surround);
