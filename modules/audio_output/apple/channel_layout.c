/*****************************************************************************
 * channel_layout.c: Common Channel Layout code for iOS and macOS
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

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_aout.h>

#include <stdckdint.h>
#include <CoreAudio/CoreAudioTypes.h>
#include "channel_layout.h"

static const struct
{
    vlc_channel_mask   vlc_channel;
    AudioChannelLabel  apple_channel;
} coreaudio_vlc_channels[] =
{
    { AOUT_CHAN_LEFT,                      kAudioChannelLabel_Left },
    { AOUT_CHAN_RIGHT,                     kAudioChannelLabel_Right },
    { AOUT_CHAN_CENTER,                    kAudioChannelLabel_Center },
    { AOUT_CHAN_LFE,                       kAudioChannelLabel_LFEScreen },
    { AOUT_CHAN_REARLEFT,                  kAudioChannelLabel_LeftSurround },
    { AOUT_CHAN_REARRIGHT,                 kAudioChannelLabel_RightSurround },
    { AOUT_CHAN_MIDDLELEFT,                kAudioChannelLabel_RearSurroundLeft },
    { AOUT_CHAN_MIDDLERIGHT,               kAudioChannelLabel_RearSurroundRight },
    { AOUT_CHAN_REARCENTER,                kAudioChannelLabel_CenterSurround },
};

static vlc_channel_mask VLCSwapRearChannel(vlc_channel_mask chan)
{
    switch(chan)
    {
        case AOUT_CHAN_MIDDLELEFT:  return AOUT_CHAN_REARLEFT;
        case AOUT_CHAN_MIDDLERIGHT: return AOUT_CHAN_REARRIGHT;
        case AOUT_CHAN_REARLEFT:    return AOUT_CHAN_MIDDLELEFT;
        case AOUT_CHAN_REARRIGHT:   return AOUT_CHAN_MIDDLERIGHT;
        default:                    return chan;
    }
}

static AudioChannelLabel
VlcChanToAudioChannelLabel(vlc_channel_mask chan, bool swap_rear_surround)
{
    if (swap_rear_surround)
        chan = VLCSwapRearChannel(chan);

    for (size_t i = 0; i < ARRAY_SIZE(coreaudio_vlc_channels); i++)
    {
        if (chan == coreaudio_vlc_channels[i].vlc_channel)
            return coreaudio_vlc_channels[i].apple_channel;
    }
    vlc_assert_unreachable();
}

vlc_channel_mask
AudioChannelLabelToVlcChan(AudioChannelLabel chan, bool swap_rear_surround)
{
    /* maps auhal channels to vlc ones */
    switch (chan)
    {
        case kAudioChannelLabel_Left:
            return AOUT_CHAN_LEFT;
        case kAudioChannelLabel_Right:
            return AOUT_CHAN_RIGHT;
        case kAudioChannelLabel_Center:
            return AOUT_CHAN_CENTER;
        case kAudioChannelLabel_LFEScreen:
            return AOUT_CHAN_LFE;
        case kAudioChannelLabel_LeftSurround:
            return swap_rear_surround ? AOUT_CHAN_MIDDLELEFT
                                      : AOUT_CHAN_REARLEFT;
        case kAudioChannelLabel_RightSurround:
            return swap_rear_surround ? AOUT_CHAN_MIDDLERIGHT
                                      : AOUT_CHAN_REARRIGHT;
        case kAudioChannelLabel_RearSurroundLeft:
            return swap_rear_surround ? AOUT_CHAN_REARLEFT
                                      : AOUT_CHAN_MIDDLELEFT;
        case kAudioChannelLabel_RearSurroundRight:
            return swap_rear_surround ? AOUT_CHAN_REARRIGHT
                                      : AOUT_CHAN_MIDDLERIGHT;
        case kAudioChannelLabel_CenterSurround:
            return AOUT_CHAN_REARCENTER;
        case kAudioChannelLabel_LeftSurroundDirect:
            return AOUT_CHAN_MIDDLELEFT;
        case kAudioChannelLabel_RightSurroundDirect:
            return AOUT_CHAN_MIDDLERIGHT;
        default:
            return 0;
    }
}

int
channel_layout_MapFromVLC(audio_output_t *p_aout, const audio_sample_format_t *fmt,
                          AudioChannelLayout **inlayoutp, size_t *inlayout_size)
{
    unsigned channels = aout_FormatNbChannels(fmt);
    size_t size;

    /* Stereo on xros via avsb doesn't work with the UseChannelDescriptions
     * tag, so use Mono and Stereo tags. */
    if (channels <= 2)
    {
        size = sizeof(AudioChannelLayout);
        AudioChannelLayout *inlayout = malloc(size);
        if (inlayout == NULL)
            return VLC_ENOMEM;
        *inlayoutp = inlayout;
        *inlayout_size = size;

        if (channels == 1)
            inlayout->mChannelLayoutTag = kAudioChannelLayoutTag_Mono;
        else
            inlayout->mChannelLayoutTag =
                p_aout->current_sink_info.headphones ?
                    kAudioChannelLayoutTag_StereoHeadphones :
                    kAudioChannelLayoutTag_Stereo;

        return VLC_SUCCESS;
    }

    if (ckd_mul(&size, channels, sizeof(AudioChannelDescription)) ||
        ckd_add(&size, size, sizeof(AudioChannelLayout)))
        return VLC_ENOMEM;
    AudioChannelLayout *inlayout = malloc(size);
    if (inlayout == NULL)
        return VLC_ENOMEM;

    *inlayoutp = inlayout;
    *inlayout_size = size;
    inlayout->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
    inlayout->mNumberChannelDescriptions = aout_FormatNbChannels(fmt);

    bool swap_rear_surround = (fmt->i_physical_channels & AOUT_CHANS_7_0) == AOUT_CHANS_7_0;
    if (swap_rear_surround)
        msg_Dbg(p_aout, "swapping Surround and RearSurround channels "
                "for 7.1 Rear Surround");
    unsigned chan_idx = 0;
    for (unsigned i = 0; i < AOUT_CHAN_MAX; ++i)
    {
        vlc_channel_mask vlcchan = pi_vlc_chan_order_wg4[i];
        if ((vlcchan & fmt->i_physical_channels) == 0)
            continue;

        inlayout->mChannelDescriptions[chan_idx].mChannelLabel =
            VlcChanToAudioChannelLabel(vlcchan, swap_rear_surround);
        inlayout->mChannelDescriptions[chan_idx].mChannelFlags =
            kAudioChannelFlags_AllOff;
        chan_idx++;
    }

    msg_Dbg(p_aout, "VLC keeping the same input layout");

    return VLC_SUCCESS;
}
