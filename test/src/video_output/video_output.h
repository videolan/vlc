/*****************************************************************************
 * video_output.h: test for the video output pipeline
 *****************************************************************************
 * Copyright (C) 2021 VideoLabs
 *
 * Author: Alexandre Janniaux <ajanni@videolabs.io>
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published
 * by the Free Software Foundation; either version 2.1 of the License, or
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

#include <vlc_fourcc.h>
#include <vlc_codec.h>
#include <vlc_filter.h>
#include <vlc_player.h>
#include <vlc_subpicture.h>
#include <vlc_vout_display.h>
#include <vlc_window.h>


#define TEST_FLAG_CONVERTER 0x01
#define TEST_FLAG_FILTER 0x02

struct vout_scenario {
    const char *source;
    void (*decoder_setup)(decoder_t *);
    void (*decoder_decode)(decoder_t *, block_t *);
    int  (*display_setup)(vout_display_t *, video_format_t *,
                          struct vlc_video_context *);
    void (*display_prepare)(vout_display_t *, picture_t *,
                            const struct vlc_render_subpicture *);
    void (*display_display)(vout_display_t *, picture_t *);
    int  (*display_change_projection)(vout_display_t *,
                                      video_projection_mode_t);
    void (*filter_setup)(filter_t *);
    void (*converter_setup)(filter_t *);

    /* Subpictures enabled, with text_render as text renderer */
    bool spu;
    subpicture_region_t *(*text_render)(filter_t *,
                                        const subpicture_region_t *,
                                        const vlc_fourcc_t *);
    /* URL of a subtitle file played with the source */
    const char *subtitles;

    /* converter_open refuses what is left to the real modules */
    int (*converter_open)(filter_t *);
    picture_t *(*converter_filter)(filter_t *, picture_t *);

    /* The window can be kept between those calls, to resize it */
    void (*window_setup)(vlc_window_t *);
    void (*window_close)(vlc_window_t *);

    /* Drives the playback, instead of waiting for the end of the scenario */
    void (*run)(vlc_player_t *);
};


void vout_scenario_init(void);
void vout_scenario_wait(struct vout_scenario *scenario);
extern size_t vout_scenarios_count;
extern struct vout_scenario vout_scenarios[];

/* Subtitles blended by the core in the pictures: video_output_spu.c */
extern const char vout_spu_source[];
extern const char vout_spu_subtitles[];
void vout_spu_decoder_setup_memory(decoder_t *);
void vout_spu_decoder_setup_opaque(decoder_t *);
void vout_spu_decoder_setup_whole(decoder_t *);
void vout_spu_decoder_setup_rotated(decoder_t *);
void vout_spu_decoder_setup_blending(decoder_t *);
void vout_spu_decoder_decode(decoder_t *, block_t *);
int  vout_spu_converter_open(filter_t *);
picture_t *vout_spu_converter_filter(filter_t *, picture_t *);
subpicture_region_t *vout_spu_text_render(filter_t *,
                                          const subpicture_region_t *,
                                          const vlc_fourcc_t *);
void vout_spu_window_setup(vlc_window_t *);
void vout_spu_window_close(vlc_window_t *);
int  vout_spu_display_setup(vout_display_t *, video_format_t *,
                            struct vlc_video_context *);
void vout_spu_display_prepare(vout_display_t *, picture_t *,
                              const struct vlc_render_subpicture *);
void vout_spu_run_memory(vlc_player_t *);
void vout_spu_run_opaque(vlc_player_t *);
void vout_spu_run_whole(vlc_player_t *);
void vout_spu_run_rotated(vlc_player_t *);
void vout_spu_run_blending(vlc_player_t *);
