/*****************************************************************************
 * video_output.c: test for the video output pipeline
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

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

/* Define a builtin module for mocked parts */
#define MODULE_NAME test_vout_mock
#undef VLC_DYNAMIC_PLUGIN

#include "../../libvlc/test.h"
#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_access.h>
#include <vlc_demux.h>
#include <vlc_codec.h>
#include <vlc_window.h>
#include <vlc_interface.h>
#include <vlc_player.h>
#include <vlc_filter.h>
#include <vlc_vout_display.h>

#include <limits.h>

#include "video_output.h"
#include "../lib/libvlc_internal.h"

static const char dec_dev_arg[] = "--dec-dev=" MODULE_STRING;

const char vlc_module_name[] = MODULE_STRING;

static size_t current_scenario;

static void DecoderDeviceClose(struct vlc_decoder_device *device)
    { VLC_UNUSED(device); }

static const struct vlc_decoder_device_operations decoder_device_ops =
{
    .close = DecoderDeviceClose,
};

static int OpenDecoderDevice(
        struct vlc_decoder_device *device,
        vlc_window_t *window
) {
    VLC_UNUSED(window);
    device->ops = &decoder_device_ops;
    /* Pick any valid one, we'll not use the module which can make use of
     * the private parts. */
    device->type = VLC_DECODER_DEVICE_VAAPI;
    return VLC_SUCCESS;
}

static int DecoderDecode(decoder_t *dec, block_t *block)
{
    if (block == NULL)
        return VLC_SUCCESS;

    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    assert(scenario->decoder_decode != NULL);
    scenario->decoder_decode(dec, block);

    return VLC_SUCCESS;
}

static void CloseDecoder(vlc_object_t *obj)
{
    decoder_t *dec = (decoder_t*)obj;
    struct vlc_video_context *vctx = dec->p_sys;
    if (vctx)
        vlc_video_context_Release(vctx);
}

static int OpenDecoder(vlc_object_t *obj)
{
    decoder_t *dec = (decoder_t*)obj;

    struct vlc_decoder_device *device = decoder_GetDecoderDevice(dec);
    assert(device);
    vlc_decoder_device_Release(device);

    dec->pf_decode = DecoderDecode;
    // Necessary ?
    es_format_Clean(&dec->fmt_out);
    es_format_Copy(&dec->fmt_out, dec->fmt_in);

    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    assert(scenario->decoder_setup != NULL);
    scenario->decoder_setup(dec);

    msg_Dbg(obj, "Decoder chroma %4.4s -> %4.4s size %ux%u",
            (const char *)&dec->fmt_in->i_codec,
            (const char *)&dec->fmt_out.i_codec,
            dec->fmt_out.video.i_width, dec->fmt_out.video.i_height);

    return VLC_SUCCESS;
}

static int OpenFilter(filter_t *filter)
{
    static const struct vlc_filter_operations ops = {
        .filter_video = NULL,
        .close = NULL,
    };
    filter->ops = &ops;

    return VLC_SUCCESS;
}

static picture_t *ConverterFilter(filter_t *filter, picture_t *input)
{
    video_format_Clean(&input->format);
    video_format_Copy(&input->format, &filter->fmt_out.video);
    return input;
}

static picture_t *ScenarioConverterFilter(filter_t *filter, picture_t *input)
{
    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    return scenario->converter_filter(filter, input);
}

static int OpenConverter(filter_t *filter)
{
    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    if (scenario->converter_open != NULL)
    {
        int ret = scenario->converter_open(filter);
        if (ret != VLC_SUCCESS)
            return ret;

        static const struct vlc_filter_operations scenario_ops = {
            .filter_video = ScenarioConverterFilter,
        };
        filter->ops = &scenario_ops;
        return VLC_SUCCESS;
    }

    msg_Dbg(filter, "converter chroma %4.4s -> %4.4s size %ux%u -> %ux%u",
            (const char *)&filter->fmt_in.i_codec,
            (const char *)&filter->fmt_out.i_codec,
            filter->fmt_in.video.i_width, filter->fmt_in.video.i_height,
            filter->fmt_out.video.i_width, filter->fmt_out.video.i_height);

    assert(scenario->converter_setup != NULL);
    scenario->converter_setup(filter);

    static const struct vlc_filter_operations ops = {
        .filter_video = ConverterFilter,
        .close = NULL,
    };
    filter->ops = &ops;

    return VLC_SUCCESS;
}

static subpicture_region_t *RendererRender(filter_t *filter,
                                           const subpicture_region_t *region,
                                           const vlc_fourcc_t *chroma_list)
{
    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    return scenario->text_render(filter, region, chroma_list);
}

static void RendererClose(filter_t *filter)
    { VLC_UNUSED(filter); }

static int OpenRenderer(filter_t *filter)
{
    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    if (scenario->text_render == NULL)
        return VLC_EGENERIC;

    static const struct vlc_filter_operations ops = {
        .render = RendererRender,
        .close = RendererClose,
    };
    filter->ops = &ops;
    return VLC_SUCCESS;
}

static int WindowEnable(vlc_window_t *wnd, const vlc_window_cfg_t *cfg)
{
    vlc_window_ReportSize(wnd, cfg->width, cfg->height);
    return VLC_SUCCESS;
}

static void WindowDestroy(vlc_window_t *wnd)
{
    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    if (scenario->window_close != NULL)
        scenario->window_close(wnd);
}

static int OpenWindow(vlc_window_t *wnd)
{
    static const struct vlc_window_operations ops = {
        .enable = WindowEnable,
        .resize = vlc_window_ReportSize,
        .destroy = WindowDestroy,
    };
    wnd->type = VLC_WINDOW_TYPE_DUMMY;
    wnd->ops = &ops;

    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    if (scenario->window_setup != NULL)
        scenario->window_setup(wnd);
    return VLC_SUCCESS;
}

static void Prepare(vout_display_t *vd, picture_t *picture,
                    const struct vlc_render_subpicture *subpic,
                    vlc_tick_t date)
{
    VLC_UNUSED(date);

    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    if (scenario->display_prepare != NULL)
        scenario->display_prepare(vd, picture, subpic);
}

static void Display(vout_display_t *vd, picture_t *picture)
{
    (void) vd;
    (void) picture;
}

static int ChangeSourceProjection(vout_display_t *vd,
                                  video_projection_mode_t projection)
{
    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    /* Otherwise nothing changes it, and the display was opened with it */
    assert(scenario->display_change_projection != NULL);
    return scenario->display_change_projection(vd, projection);
}

static int SetDisplaySize(vout_display_t *vd, unsigned width, unsigned height)
{
    VLC_UNUSED(vd); VLC_UNUSED(width); VLC_UNUSED(height);
    return VLC_SUCCESS;
}

static int OpenDisplay(vout_display_t *vd, video_format_t *fmtp,
                       struct vlc_video_context *vctx)
{
    static const struct vlc_display_operations ops =
    {
        .prepare = Prepare,
        .display = Display,
        .change_source_projection = ChangeSourceProjection,
        .set_display_size = SetDisplaySize,
    };
    vd->ops = &ops;

    struct vout_scenario *scenario = &vout_scenarios[current_scenario];
    assert(scenario->display_setup != NULL);
    int ret = scenario->display_setup(vd, fmtp, vctx);

    msg_Dbg(vd, "vout display chroma %4.4s size %ux%u -> %ux%u",
            (const char *)&fmtp->i_chroma,
            fmtp->i_width, fmtp->i_height,
            fmtp->i_width, fmtp->i_height);

    return ret;
}

static void play_scenario(intf_thread_t *intf, struct vout_scenario *scenario)
{
    vout_scenario_init();
    input_item_t *media = input_item_New(scenario->source, "dummy");
    assert(media);

    if (scenario->subtitles != NULL)
    {
        input_item_slave_t *slave =
            input_item_slave_New(scenario->subtitles, SLAVE_TYPE_SPU,
                                 SLAVE_PRIORITY_USER);
        assert(slave != NULL);
        int ret = input_item_AddSlave(media, slave);
        assert(ret == VLC_SUCCESS);
    }

    /* TODO: Codec doesn't seem to have effect in transcode:
     * - add a test that --codec works?
     * - do not use --codec at all here? */

    var_Create(intf, "codec", VLC_VAR_STRING);
    var_SetString(intf, "codec", MODULE_STRING);

    var_Create(intf, "vout", VLC_VAR_STRING);
    var_SetString(intf, "vout", MODULE_STRING);

    var_Create(intf, "window", VLC_VAR_STRING);
    var_SetString(intf, "window", MODULE_STRING);

    /* The tests run without subpictures, unless the scenario needs them */
    var_Create(intf, "spu", VLC_VAR_BOOL);
    var_SetBool(intf, "spu", scenario->spu);
    var_Create(intf, "sub-track", VLC_VAR_INTEGER);
    var_SetInteger(intf, "sub-track", scenario->spu ? 0 : -1);
    var_Create(intf, "text-renderer", VLC_VAR_STRING);
    var_SetString(intf, "text-renderer",
                  scenario->spu ? MODULE_STRING : "dummy");

    vlc_player_t *player = vlc_player_New(&intf->obj,
        VLC_PLAYER_LOCK_NORMAL);
    assert(player);

    vlc_player_Lock(player);
    vlc_player_SetCurrentMedia(player, media);
    vlc_player_Start(player);
    vlc_player_Unlock(player);

    if (scenario->run != NULL)
        scenario->run(player);
    else
        vout_scenario_wait(scenario);

    vlc_player_Delete(player);
    input_item_Release(media);

    var_Destroy(intf, "text-renderer");
    var_Destroy(intf, "sub-track");
    var_Destroy(intf, "spu");
    var_Destroy(intf, "window");
    var_Destroy(intf, "vout");
    var_Destroy(intf, "codec");
}

static int OpenIntf(vlc_object_t *obj)
{
    intf_thread_t *intf = (intf_thread_t*)obj;

    msg_Info(intf, "Starting tests");
    while (current_scenario < vout_scenarios_count)
    {
        msg_Info(intf, " - Running vout scenario %zu", current_scenario);
        play_scenario(intf, &vout_scenarios[current_scenario]);
        current_scenario++;
    }

    return VLC_SUCCESS;
}

/**
 * Inject the mocked modules as a static plugin:
 *  - access for triggering the correct decoder
 *  - decoder for generating video format and context
 *  - filter for generating video format and context
 *  - encoder to check the previous video format and context
 **/
vlc_module_begin()
    set_callbacks(OpenDecoder, CloseDecoder)
    set_capability("video decoder", INT_MAX)

    add_submodule()
        set_callback_dec_device(OpenDecoderDevice, 0)

    add_submodule()
        set_callback_video_filter(OpenFilter)

    add_submodule()
        set_callback_video_converter(OpenConverter, INT_MAX)

    add_submodule()
        set_callback_text_renderer(OpenRenderer, 0)

    add_submodule()
        set_callback(OpenWindow)
        set_capability("vout window", INT_MAX)

    add_submodule()
        set_callback_display(OpenDisplay, 0)

    /* Interface module to avoid casting libvlc_instance_t to object */
    add_submodule()
        set_callback(OpenIntf)
        set_capability("interface", 0)

vlc_module_end()

VLC_EXPORT const vlc_plugin_cb vlc_static_modules[] = {
    VLC_SYMBOL(vlc_entry),
    NULL
};

int main( int argc, char **argv )
{
    (void)argc; (void)argv;
    test_init();

    const char * const args[] = {
        "-vvv", "--vout=dummy", "--aout=dummy", "--text-renderer=dummy",
        "--no-auto-preparse", dec_dev_arg,
        "--no-spu", "--no-osd", "--no-video-title-show",
    };

    libvlc_instance_t *vlc = libvlc_new(ARRAY_SIZE(args), args);


    libvlc_InternalAddIntf(vlc->p_libvlc_int, MODULE_STRING);
    libvlc_InternalPlay(vlc->p_libvlc_int);

    libvlc_release(vlc);
    assert(vout_scenarios_count == current_scenario);
    return 0;
}
