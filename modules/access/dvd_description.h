/*****************************************************************************
 * dvd_description.h: DVD audio/subtitle code_extension description tables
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

#include <dvdread/version.h>
#include <dvdread/ifo_types.h>
#include <vlc_memstream.h>

/**
 * DVD audio track code_extension values as defined in the DVD-Video spec.
 * Maps audio_attr_t.code_extension to translatable description strings.
 */
static const char *const dvd_audio_code_ext[] = {
    /* 0 unspecified */ NULL,
    /* 1 normal */      NULL,
    /* 2 */ N_("Audio for visually impaired"),
    /* 3 */ N_("Director's comments"),
    /* 4 */ N_("Alternate director's comments"),
};

/* older libdvdread does not have this enum yet */
#if DVDREAD_VERSION < DVDREAD_VERSION_CODE(7, 1, 0)
# define DVD_SUBP_CODE_EXT_FORCED 9
#endif

/**
 * DVD subtitle track code_extension values as defined in the DVD-Video spec.
 * Maps subp_attr_t.code_extension to translatable description strings.
 */
static const char *const dvd_spu_code_ext[] = {
    /* 0 unspecified */ NULL,
    /* 1 normal */      NULL,
    /* 2 */ N_("Large"),
    /* 3 */ N_("For children"),
    /* 4 */ NULL,
    /* 5 */ N_("Closed caption"),
    /* 6 */ N_("Closed caption (large)"),
    /* 7 */ N_("Closed caption (children)"),
    /* 8 */ NULL,
    /* 9 */ N_("Forced caption"),
    /* 10 */ NULL,
    /* 11 */ NULL,
    /* 12 */ NULL,
    /* 13 */ N_("Director's comments"),
    /* 14 */ N_("Director's comments (large)"),
    /* 15 */ N_("Director's comments (children)"),
};

/* application type of a title set
 * kept in the low 4 bits of vtsi_mat_t.vts_category
 * 1 means every title of the set is one karaoke song */
#define DVD_VTS_APP_KARAOKE 1

/* song sections of a karaoke title
 * indexed by cell_playback_t.cell_type
 * the player names chapters after them
 * 0 means the disc did not type its cells
 * only meaningful inside a karaoke title set
 * the values are the DVD-Video karaoke cell types listed in US 7286750 B2
 * names follow the karaoke application cell types on mpucoder.com/DVD/pgc.html */
static const char *const dvd_karaoke_cell_type[] = {
    [1]  = N_("Title picture"),
    [2]  = N_("Intro"),
    [3]  = N_("Song"),
    [4]  = N_("First climax"),
    [5]  = N_("Second climax"),
    [6]  = N_("Male vocal"),
    [7]  = N_("Female vocal"),
    [8]  = N_("Mixed vocals"),
    [9]  = N_("Interlude"),
    [10] = N_("Interlude fade-in"),
    [11] = N_("Interlude fade-out"),
    [12] = N_("First ending"),
    [13] = N_("Second ending"),
};

/* audio_attr_t.application_mode
 * 3 is reserved */
enum dvd_audio_app_mode
{
    DVD_AUDIO_APP_MODE_UNSPECIFIED = 0,
    DVD_AUDIO_APP_MODE_KARAOKE     = 1,
    DVD_AUDIO_APP_MODE_SURROUND    = 2,
};

/* channel layouts of a karaoke stream
 * indexed by audio_attr_t.app_info.karaoke.channel_assignment
 * the codes are the AC-3 acmod of the stream
 * channels are in bitstream order from ATSC A/52 Annex C Table C3.1
 * L and R hold the backing music
 * M holds the guide melody
 * V1 and V2 hold the guide vocals */
static const char *const dvd_karaoke_layout[8] = {
    [2] = N_("Karaoke without guide vocal"),                  /* L R */
    [3] = N_("Karaoke with separate guide melody"),           /* L M R */
    [4] = N_("Karaoke with separate guide vocal"),            /* L R V1 */
    [5] = N_("Karaoke with separate guide melody and vocal"), /* L M R V1 */
    [6] = N_("Karaoke with separate guide vocals"),           /* L R V1 V2 */
    [7] = N_("Karaoke with separate guide melody and vocals"),/* L M R V1 V2 */
};

/* track label for a karaoke audio stream
 * NULL for any other stream
 * the caller frees it
 * a karaoke title keeps the guide vocal on channels of its own
 * or offers two stereo streams with and without the guide vocal mixed in
 * only the stream without it uses the karaoke application mode
 * so the one with it is found by being plain stereo in a karaoke title set
 * a code_extension label such as a commentary rules that guess out
 * both streams fill the karaoke fields of app_info
 * karaoke_vts is true when any audio stream of the title set is karaoke */
static inline char *dvd_karaoke_description( const audio_attr_t *attr,
                                             bool karaoke_vts )
{
    const char *base;
    const unsigned layout = attr->app_info.karaoke.channel_assignment;

    if( attr->application_mode == DVD_AUDIO_APP_MODE_KARAOKE )
    {
        if( attr->channels == 1 ) /* stereo */
            base = N_("Karaoke without guide vocal");
        else if( attr->channels > 1 && layout < ARRAY_SIZE(dvd_karaoke_layout)
              && dvd_karaoke_layout[layout] )
            base = dvd_karaoke_layout[layout];
        else
            base = N_("Karaoke");
    }
    else if( karaoke_vts
          && attr->application_mode == DVD_AUDIO_APP_MODE_UNSPECIFIED
          && attr->channels == 1
          && ( attr->code_extension >= ARRAY_SIZE(dvd_audio_code_ext)
            || !dvd_audio_code_ext[attr->code_extension] ) )
        base = N_("Karaoke with guide vocal");
    else
        return NULL;

    struct vlc_memstream ms;
    vlc_memstream_open( &ms );
    vlc_memstream_puts( &ms, vlc_gettext( base ) );
    if( attr->app_info.karaoke.mode )
        vlc_memstream_printf( &ms, ", %s", _("duet") );
    if( attr->app_info.karaoke.mc_intro )
        vlc_memstream_printf( &ms, ", %s", _("MC intro") );
    if( attr->app_info.karaoke.version )
        vlc_memstream_printf( &ms, _(", performance %u"),
                              attr->app_info.karaoke.version + 1u );
    return vlc_memstream_close( &ms ) ? NULL : ms.ptr;
}
