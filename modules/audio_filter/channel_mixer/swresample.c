// Copyright © 2026 VideoLabs, VLC authors and VideoLAN
// SPDX-License-Identifier: ISC
//
// Authors: Steve Lhomme <robux4@videolabs.io>

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_filter.h>
#include <vlc_aout.h>

#include "../../codec/avcodec/avcommon.h"
#include <libswresample/swresample.h>
#include <libavutil/opt.h>

#include <stdbit.h>

static int CreateMatrixMixer( vlc_object_t * );

vlc_module_begin ()
    set_description( N_("Audio filter to remap audio channels with libswresample") )
    set_capability( "audio converter", 4 )
    set_subcategory( SUBCAT_AUDIO_AFILTER )
    set_callback( CreateMatrixMixer )
vlc_module_end ()

struct resample_sys
{
    SwrContext *swr;
    enum AVSampleFormat in_fmt;
    enum AVSampleFormat out_fmt;
};

static int VLCtoLibavLayout(vlc_channel_mask mask, AVChannelLayout *layout)
{
    if (av_channel_layout_custom_init( layout, stdc_count_ones(mask) ) != 0)
        return VLC_EGENERIC;

    for( size_t i = 0, av_idx = 0; i < ARRAY_SIZE(pi_vlc_chan_order_wg4) - 1; i++ )
    {
        vlc_channel_mask channel = mask & pi_vlc_chan_order_wg4[i];
        if (!channel)
            continue;
        for (size_t j=0; j < ARRAY_SIZE(pi_channels_map); j++)
        {
            if (pi_channels_map[j].vlc_channel == channel)
            {
                layout->u.map[av_idx].id = stdc_first_trailing_one( pi_channels_map[j].lavc_channel ) - 1;
                mask &= ~pi_vlc_chan_order_wg4[i];
                av_idx++;
                break;
            }
        }
    }
    if (mask != 0) // not all channels are properly mapped
    {
        av_channel_layout_uninit( layout );
        return VLC_EGENERIC;
    }

    return VLC_SUCCESS;
}

static enum AVSampleFormat VLCFormatToLibav(vlc_fourcc_t format)
{
    static const vlc_fourcc_t fcc[] = {
        [AV_SAMPLE_FMT_U8]    = VLC_CODEC_U8,
        [AV_SAMPLE_FMT_S16]   = VLC_CODEC_S16N,
        [AV_SAMPLE_FMT_S32]   = VLC_CODEC_S32N,
        [AV_SAMPLE_FMT_FLT]   = VLC_CODEC_FL32,
        [AV_SAMPLE_FMT_DBL]   = VLC_CODEC_FL64,
        [AV_SAMPLE_FMT_U8P]   = VLC_CODEC_U8,
        [AV_SAMPLE_FMT_S16P]  = VLC_CODEC_S16N,
        [AV_SAMPLE_FMT_S32P]  = VLC_CODEC_S32N,
        [AV_SAMPLE_FMT_FLTP]  = VLC_CODEC_FL32,
        [AV_SAMPLE_FMT_DBLP]  = VLC_CODEC_FL64,
    };

    for(int i = 0; i<(int)ARRAY_SIZE(fcc); i++)
    {
        if (fcc[i] == format)
            return i;
    }

    return AV_SAMPLE_FMT_NONE;
}


static block_t * MatrixMix(filter_t *p_filter, block_t *p_in_buf)
{
    struct resample_sys *sys = p_filter->p_sys;

    size_t i_out_size = p_in_buf->i_nb_samples
                      * p_filter->fmt_out.audio.i_bitspersample
                      * stdc_count_ones(p_filter->fmt_out.audio.i_physical_channels) / 8;

    block_t *p_out_buf = block_Alloc( i_out_size );
    if( unlikely(p_out_buf == NULL) )
    {
        block_Release( p_in_buf );
        return NULL;
    }

    p_out_buf->i_nb_samples = p_in_buf->i_nb_samples;
    p_out_buf->i_dts        = p_in_buf->i_dts;
    p_out_buf->i_pts        = p_in_buf->i_pts;
    p_out_buf->i_length     = p_in_buf->i_length;

    uint8_t *output = p_out_buf->p_buffer;
    uint8_t *input = p_in_buf->p_buffer;

    int out_samples;
    out_samples = swr_convert(sys->swr, &output, p_in_buf->i_nb_samples,
                                    (const uint8_t **)&input, p_in_buf->i_nb_samples);
    block_Release( p_in_buf );
    if (out_samples < 0)
    {
        block_Release(p_out_buf);
        p_out_buf = NULL;
    }
    return p_out_buf;
}

static void Close( filter_t *p_filter )
{
    struct resample_sys *sys = p_filter->p_sys;
    swr_free( &sys->swr );
}

int CreateMatrixMixer( vlc_object_t *o )
{
    filter_t *p_filter = (filter_t *)o;
    const audio_format_t *infmt = &p_filter->fmt_in.audio;
    const audio_format_t *outfmt = &p_filter->fmt_out.audio;

    if( infmt->i_physical_channels == outfmt->i_physical_channels
     || infmt->i_rate != outfmt->i_rate
     || infmt->channel_type  == AUDIO_CHANNEL_TYPE_AMBISONICS
     || outfmt->channel_type == AUDIO_CHANNEL_TYPE_AMBISONICS )
        // this module is only used to do channel remapping (+ format conversion)
        return VLC_EGENERIC;

    struct resample_sys *sys = (vlc_obj_malloc)(o, sizeof(*sys));
    if (unlikely(sys == NULL))
        return VLC_ENOMEM;

    sys->swr = swr_alloc();
    if (unlikely(sys->swr == NULL))
        return VLC_ENOMEM;

    AVChannelLayout layout;
    if (VLCtoLibavLayout(infmt->i_physical_channels, &layout) != VLC_SUCCESS)
        goto error;
    av_opt_set_chlayout(sys->swr, "in_chlayout", &layout, 0);
    av_channel_layout_uninit( &layout );

    if (VLCtoLibavLayout(outfmt->i_physical_channels, &layout) != VLC_SUCCESS)
        goto error;
    av_opt_set_chlayout(sys->swr, "out_chlayout", &layout, 0);
    av_channel_layout_uninit( &layout );

    sys->in_fmt = VLCFormatToLibav(infmt->i_format);
    if (sys->in_fmt == AV_SAMPLE_FMT_NONE)
        goto error;
    av_opt_set_sample_fmt(sys->swr, "in_sample_fmt",  sys->in_fmt, 0);

    sys->out_fmt = VLCFormatToLibav(outfmt->i_format);
    if (sys->out_fmt == AV_SAMPLE_FMT_NONE)
        goto error;
    av_opt_set_sample_fmt(sys->swr, "out_sample_fmt",  sys->out_fmt, 0);

    av_opt_set_int(sys->swr, "in_sample_rate",  infmt->i_rate,  0);
    av_opt_set_int(sys->swr, "out_sample_rate", outfmt->i_rate, 0);

    if (swr_init(sys->swr) != 0)
        goto error;

    static const struct vlc_filter_operations matrix_filter_ops = {
        .filter_audio = MatrixMix, .close = Close
    };

    p_filter->ops = &matrix_filter_ops;
    p_filter->p_sys = sys;

    return VLC_SUCCESS;

error:
    swr_free( &sys->swr );
    return VLC_EGENERIC;
}
