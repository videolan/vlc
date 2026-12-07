/*****************************************************************************
 * windows_audio_common.h: Windows Audio common code
 *****************************************************************************
 * Copyright (C) 2001-2013 VideoLAN
 *
 * Authors: Denis Charmet <typx@videolan.org>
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
#ifndef DMX_WINDOWS_AUDIO_COMMONS_H
#define DMX_WINDOWS_AUDIO_COMMONS_H

#include <vlc_aout.h>
#include <vlc_codecs.h>

/* The order in which channels are found in WAVEFORMATEXTENSIBLE related formats
 * expressed as VLC channels, 0 terminated
 */
static const uint32_t vlc_wave_channel_order[] = {
    AOUT_CHAN_LEFT, AOUT_CHAN_RIGHT,
    AOUT_CHAN_CENTER, AOUT_CHAN_LFE,
    AOUT_CHAN_REARLEFT, AOUT_CHAN_REARRIGHT, AOUT_CHAN_REARCENTER,
    AOUT_CHAN_MIDDLELEFT, AOUT_CHAN_MIDDLERIGHT,
    0
};

/* WAVEFORMATEXTENSIBLE channels in pi_vlc_chan_order_wg4 order, 0 terminated
 */
static const uint32_t pi_channels_in[] = {
    WAVE_SPEAKER_FRONT_LEFT, WAVE_SPEAKER_FRONT_RIGHT,
    WAVE_SPEAKER_SIDE_LEFT, WAVE_SPEAKER_SIDE_RIGHT,
    WAVE_SPEAKER_BACK_LEFT, WAVE_SPEAKER_BACK_RIGHT, WAVE_SPEAKER_BACK_CENTER,
    WAVE_SPEAKER_FRONT_CENTER, WAVE_SPEAKER_LOW_FREQUENCY,
    0
};

/* WAVEFORMATEXTENSIBLE channels in WAVEFORMATEXTENSIBLE order, 0 terminated
 */
static const uint32_t pi_channels_wfex[] = {
    WAVE_SPEAKER_FRONT_LEFT, WAVE_SPEAKER_FRONT_RIGHT,
    WAVE_SPEAKER_FRONT_CENTER, WAVE_SPEAKER_LOW_FREQUENCY,
    WAVE_SPEAKER_BACK_LEFT, WAVE_SPEAKER_BACK_RIGHT, WAVE_SPEAKER_BACK_CENTER,
    WAVE_SPEAKER_SIDE_LEFT, WAVE_SPEAKER_SIDE_RIGHT, 0
};

static const struct {
    uint32_t         wav_channel; // DWORD
    vlc_channel_mask vlc_channel;
} wfx_remapping[] =
{
    { WAVE_SPEAKER_FRONT_LEFT,            AOUT_CHAN_LEFT },
    { WAVE_SPEAKER_FRONT_RIGHT,           AOUT_CHAN_RIGHT },
    { WAVE_SPEAKER_FRONT_CENTER,          AOUT_CHAN_CENTER },
    { WAVE_SPEAKER_LOW_FREQUENCY,         AOUT_CHAN_LFE },
    { WAVE_SPEAKER_BACK_LEFT,             AOUT_CHAN_REARLEFT },
    { WAVE_SPEAKER_BACK_RIGHT,            AOUT_CHAN_REARRIGHT },
    { WAVE_SPEAKER_BACK_CENTER,           AOUT_CHAN_REARCENTER },
    { WAVE_SPEAKER_SIDE_LEFT,             AOUT_CHAN_MIDDLELEFT },
    { WAVE_SPEAKER_SIDE_RIGHT,            AOUT_CHAN_MIDDLERIGHT },
};

static inline vlc_channel_mask getChannelMask( uint32_t * wvfextChannelMask, unsigned i_channels, unsigned * i_match )
{
    vlc_channel_mask i_channel_mask = 0;
    *i_match = 0;
    for( unsigned i = 0;
         i < ARRAY_SIZE(wfx_remapping) &&
         *i_match < i_channels; i++ )
    {
        if( *wvfextChannelMask & wfx_remapping[i].wav_channel )
        {
            *i_match += 1;

            *wvfextChannelMask &= ~wfx_remapping[i].wav_channel;
            i_channel_mask |= wfx_remapping[i].vlc_channel;
        }
    }
    return i_channel_mask;
}

static inline vlc_channel_mask windowsSpeakersToVLC(/*DWORD*/ uint32_t dwChannelMask)
{
    vlc_channel_mask i_physical_channels = 0;
    for (size_t i=0; i<ARRAY_SIZE(wfx_remapping); i++)
    {
        if (dwChannelMask & wfx_remapping[i].wav_channel)
            i_physical_channels |= wfx_remapping[i].vlc_channel;
    }
    return i_physical_channels;
}

#endif /*DMX_WINDOWS_AUDIO_COMMONS_H*/
