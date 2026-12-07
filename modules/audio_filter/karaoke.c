/*****************************************************************************
 * karaoke.c : karaoke mode
 *****************************************************************************
 * Copyright © 2011 Rémi Denis-Courmont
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

#include <stdatomic.h>

#include <vlc_common.h>
#include <vlc_aout.h>
#include <vlc_filter.h>
#include <vlc_plugin.h>

static int Open (vlc_object_t *);

#define MELODY_TEXT N_("Guide melody")
#define MELODY_LONGTEXT N_("Keep the guide melody of karaoke streams " \
    "that carry it on a channel of its own.")
#define VOCAL_TEXT N_("Guide vocal")
#define VOCAL_LONGTEXT N_("Keep the guide vocals of karaoke streams " \
    "that carry them on channels of their own.")

vlc_module_begin ()
    set_shortname (N_("Karaoke"))
    set_description (N_("Simple Karaoke filter"))
    set_subcategory (SUBCAT_AUDIO_AFILTER)

    add_bool ("karaoke-guide-melody", true, MELODY_TEXT, MELODY_LONGTEXT)
    add_bool ("karaoke-guide-vocal", false, VOCAL_TEXT, VOCAL_LONGTEXT)

    set_capability ("audio filter", 0)
    set_callback(Open)
vlc_module_end ()

#define GUIDE_GAIN .70710678f

typedef struct
{
    atomic_bool melody;
    atomic_bool vocal;
    unsigned channels;
    int melody_index;
    unsigned vocals;
    unsigned vocal_index[AOUT_CHAN_MAX];
    float left[AOUT_CHAN_MAX];
    float right[AOUT_CHAN_MAX];
} filter_sys_t;

static block_t *Process (filter_t *, block_t *);

static int GuideCallback (vlc_object_t *obj, const char *var,
                          vlc_value_t old, vlc_value_t cur, void *data)
{
    atomic_bool *guide = data;

    atomic_store_explicit (guide, cur.b_bool, memory_order_relaxed);
    (void) obj; (void) var; (void) old;
    return VLC_SUCCESS;
}

static block_t *ProcessGuides (filter_t *filter, block_t *block)
{
    filter_sys_t *sys = filter->p_sys;
    const float melody = atomic_load_explicit (&sys->melody,
                             memory_order_relaxed) ? GUIDE_GAIN : 0.f;
    const float vocal = atomic_load_explicit (&sys->vocal,
                            memory_order_relaxed) ? GUIDE_GAIN : 0.f;

    if (sys->melody_index >= 0)
        sys->left[sys->melody_index] = sys->right[sys->melody_index] = melody;
    for (unsigned i = 0; i < sys->vocals; i++)
        sys->left[sys->vocal_index[i]] = sys->right[sys->vocal_index[i]] = vocal;

    const float *in = (const float *)block->p_buffer;
    float *out = (float *)block->p_buffer;

    for (unsigned i = block->i_nb_samples; i > 0; i--)
    {
        float l = 0.f, r = 0.f;

        for (unsigned c = 0; c < sys->channels; c++)
        {
            l += sys->left[c] * in[c];
            r += sys->right[c] * in[c];
        }
        in += sys->channels;
        *(out++) = l;
        *(out++) = r;
    }
    block->i_buffer = block->i_nb_samples * 2 * sizeof (float);
    return block;
}

static void CloseGuides (filter_t *filter)
{
    filter_sys_t *sys = filter->p_sys;
    vlc_object_t *aout = vlc_object_parent(filter);

    var_DelCallback (aout, "karaoke-guide-melody", GuideCallback, &sys->melody);
    var_DelCallback (aout, "karaoke-guide-vocal", GuideCallback, &sys->vocal);
}

static int OpenGuides (filter_t *filter)
{
    const uint32_t mask = filter->fmt_in.audio.i_physical_channels;

    if ((mask & AOUT_CHANS_STEREO) != AOUT_CHANS_STEREO)
        return VLC_EGENERIC;

    filter_sys_t *sys = vlc_obj_malloc (VLC_OBJECT(filter), sizeof (*sys));
    if (unlikely(sys == NULL))
        return VLC_ENOMEM;

    sys->channels = 0;
    sys->melody_index = -1;
    sys->vocals = 0;
    for (const uint32_t *chan = pi_vlc_chan_order_wg4; *chan; chan++)
    {
        if (!(mask & *chan))
            continue;

        const unsigned c = sys->channels++;
        sys->left[c] = *chan == AOUT_CHAN_LEFT ? 1.f : 0.f;
        sys->right[c] = *chan == AOUT_CHAN_RIGHT ? 1.f : 0.f;
        if (*chan == AOUT_CHAN_CENTER)
            sys->melody_index = c;
        else if (*chan != AOUT_CHAN_LEFT && *chan != AOUT_CHAN_RIGHT
              && *chan != AOUT_CHAN_LFE)
            sys->vocal_index[sys->vocals++] = c;
    }

    vlc_object_t *aout = vlc_object_parent(filter);
    atomic_init (&sys->melody, var_CreateGetBool (aout, "karaoke-guide-melody"));
    atomic_init (&sys->vocal, var_CreateGetBool (aout, "karaoke-guide-vocal"));
    var_AddCallback (aout, "karaoke-guide-melody", GuideCallback, &sys->melody);
    var_AddCallback (aout, "karaoke-guide-vocal", GuideCallback, &sys->vocal);

    filter->fmt_in.audio.i_format = VLC_CODEC_FL32;
    aout_FormatPrepare(&filter->fmt_in.audio);
    filter->fmt_out.audio = filter->fmt_in.audio;
    filter->fmt_out.audio.i_physical_channels = AOUT_CHANS_STEREO;
    filter->fmt_out.audio.i_chan_mode = 0;
    aout_FormatPrepare(&filter->fmt_out.audio);

    static const struct vlc_filter_operations filter_ops =
    {
        .filter_audio = ProcessGuides,
        .close = CloseGuides,
    };
    filter->p_sys = sys;
    filter->ops = &filter_ops;
    return VLC_SUCCESS;
}

static int Open (vlc_object_t *obj)
{
    filter_t *filter = (filter_t *)obj;

    if ((filter->fmt_in.audio.i_chan_mode & AOUT_CHANMODE_KARAOKE)
     && (filter->fmt_in.audio.i_physical_channels
         & ~(AOUT_CHANS_STEREO | AOUT_CHAN_LFE)))
        return OpenGuides (filter);

    if (filter->fmt_in.audio.i_channels != 2)
    {
        msg_Err (filter, "voice removal requires stereo");
        return VLC_EGENERIC;
    }

    filter->fmt_in.audio.i_format = VLC_CODEC_FL32;
    aout_FormatPrepare(&filter->fmt_in.audio);
    filter->fmt_out.audio = filter->fmt_in.audio;

    static const struct vlc_filter_operations filter_ops =
    {
        .filter_audio = Process,
    };
    filter->ops = &filter_ops;
    return VLC_SUCCESS;
}

static block_t *Process (filter_t *filter, block_t *block)
{
    const float factor = .70710678 /* 1. / sqrtf (2) */;
    float *spl = (float *)block->p_buffer;

    for (unsigned i = block->i_nb_samples; i > 0; i--)
    {
        float s = (spl[0] - spl[1]) * factor;

        *(spl++) = s;
        *(spl++) = s;
        /* TODO: set output format to mono */
    }
    (void) filter;
    return block;
}
