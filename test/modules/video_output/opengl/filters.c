/*****************************************************************************
 * filters.c: test for the OpenGL filter client code
 *****************************************************************************
 * Copyright (C) 2023 VideoLabs
 *
 * Authors: Alexandre Janniaux <ajanni@videolabs.io>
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

#ifndef VLC_TEST_OPENGL_API
# error "Define VLC_TEST_OPENGL_API to the VLC_OPENGL API to use"
#endif

/* Define a builtin module for mocked parts */
#define MODULE_NAME test_opengl
#undef VLC_DYNAMIC_PLUGIN

#include "../../../libvlc/test.h"
#include "../../../../lib/libvlc_internal.h"
#include <vlc_common.h>
#include <vlc_configuration.h> /* config_chain_t */
#include <vlc_plugin.h>
#include <vlc_codec.h>
#include <vlc_opengl.h>
#include <vlc_opengl_filter.h>
#include <vlc_opengl_sampler.h>
#include <vlc_filter.h>
#include <vlc_modules.h>
#include <vlc_vout_display.h>

#include "../../../../modules/video_output/opengl/filters.h"
#include "../../../../modules/video_output/opengl/gl_api.h"
#include "../../../../modules/video_output/opengl/importer.h"
#include "../../../../modules/video_output/opengl/importer_priv.h"

static_assert(
    VLC_TEST_OPENGL_API == VLC_OPENGL ||
    VLC_TEST_OPENGL_API == VLC_OPENGL_ES2,
    "VLC_TEST_OPENGL_API must be assigned to VLC_OPENGL or VLC_OPENGL_ES2");

const char vlc_module_name[] = MODULE_STRING;
static const uint8_t green[] = { 0x0, 0xff, 0x00, 0xff };
static const uint8_t red[] = { 0xff, 0x0, 0x0, 0xff };
static const uint8_t blue[] = { 0x00, 0x0, 0xff, 0xff };

struct test_point
{
    int x, y;
    const uint8_t *color;
};

/* The textures have the size of the planes, rounded up when it is odd */
static void test_odd_size(vlc_object_t *root)
{
    vlc_gl_t *gl = vlc_gl_CreateOffscreen(root, NULL, 3, 3,
                                          VLC_TEST_OPENGL_API, NULL, NULL);
    assert(gl != NULL);
    int ret = vlc_gl_MakeCurrent(gl);
    assert(ret == VLC_SUCCESS);

    video_format_t fmt;
    video_format_Init(&fmt, VLC_CODEC_I420);
    video_format_Setup(&fmt, VLC_CODEC_I420, 5, 3, 5, 3, 1, 1);

    struct vlc_gl_interop *interop = vlc_gl_interop_New(gl, NULL, &fmt);
    assert(interop != NULL);
    struct vlc_gl_importer *importer = vlc_gl_importer_New(interop);
    assert(importer != NULL);
    picture_t *picture = picture_NewFromFormat(&fmt);
    assert(picture != NULL);

    for (int i = 0; i < picture->i_planes; ++i)
    {
        const plane_t *plane = &picture->p[i];
        fprintf(stderr, "plane %d: %dx%d, texture %dx%d\n", i,
                plane->i_visible_pitch, plane->i_visible_lines,
                importer->glfmt.tex_widths[i], importer->glfmt.tex_heights[i]);
        assert(importer->glfmt.tex_widths[i] == plane->i_visible_pitch);
        assert(importer->glfmt.tex_heights[i] == plane->i_visible_lines);
    }

    picture_Release(picture);
    vlc_gl_importer_Delete(importer);
    vlc_gl_interop_Delete(interop);
    vlc_gl_ReleaseCurrent(gl);
    vlc_gl_Delete(gl);
}

static void test_opengl_offscreen(
        vlc_object_t *root,
        video_orientation_t orientation,
        video_multiview_mode_t multiview,
        const char *first, /* filter before the renderer */
        const config_chain_t *config, /* options of the renderer */
        struct test_point *points,
        size_t points_count
){
    struct vlc_decoder_device *device =
        vlc_decoder_device_Create(root, NULL);
    vlc_gl_t *gl = vlc_gl_CreateOffscreen(
            root, device, 3, 3, VLC_TEST_OPENGL_API, NULL, NULL);
    assert(gl != NULL);
    if (device != NULL)
        vlc_decoder_device_Release(device);

    int ret = vlc_gl_MakeCurrent(gl);
    assert(ret == VLC_SUCCESS);

    struct vlc_gl_api api;
    ret = vlc_gl_api_Init(&api, gl);
    assert(ret == VLC_SUCCESS);

    GLuint out_tex;
    api.vt.GenTextures(1, &out_tex);
    api.vt.BindTexture(GL_TEXTURE_2D, out_tex);
    api.vt.TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 3, 3, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    api.vt.BindTexture(GL_TEXTURE_2D, 0);

    GLuint out_fb;
    api.vt.GenFramebuffers(1, &out_fb);
    api.vt.BindFramebuffer(GL_FRAMEBUFFER, out_fb);
    api.vt.BindFramebuffer(GL_READ_FRAMEBUFFER, out_fb);
    api.vt.FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                GL_TEXTURE_2D, out_tex, 0);

    assert(api.vt.CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);
    GL_ASSERT_NOERROR(&api.vt);

    video_format_t fmt;
    video_format_Init(&fmt, VLC_CODEC_RGBA);
    unsigned width = multiview == MULTIVIEW_STEREO_SBS ? 6 : 3;
    unsigned height = multiview == MULTIVIEW_STEREO_TB ? 6 : 3;
    video_format_Setup(&fmt, VLC_CODEC_RGBA, width, height, width, height,
                       1, 1);
    fmt.multiview_mode = multiview;
    fmt.primaries = COLOR_PRIMARIES_UNDEF;
    fmt.space = COLOR_SPACE_UNDEF;
    fmt.transfer = TRANSFER_FUNC_UNDEF;
    fmt.projection_mode = PROJECTION_MODE_RECTANGULAR;

    struct vlc_gl_interop *interop =
        vlc_gl_interop_New(gl, NULL, &fmt);
    assert(interop != NULL);
    GL_ASSERT_NOERROR(&api.vt);

    GLint fbo_binding;
    api.vt.GetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo_binding);
    assert((GLuint)fbo_binding == out_fb);
    assert(api.vt.CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);

    struct vlc_gl_filters *filters =
        vlc_gl_filters_New(gl, &api, interop, orientation);
    assert(filters != NULL);
    GL_ASSERT_NOERROR(&api.vt);

    api.vt.GetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo_binding);
    assert((GLuint)fbo_binding == out_fb);
    assert(api.vt.CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);

    if (first != NULL)
    {
        struct vlc_gl_filter *first_filter =
            vlc_gl_filters_Append(filters, first, NULL);
        assert(first_filter != NULL);
    }

    struct vlc_gl_filter *filter =
        vlc_gl_filters_Append(filters, "renderer", config);
    assert(filter != NULL);
    GL_ASSERT_NOERROR(&api.vt);
    assert((GLuint)fbo_binding == out_fb);
    assert(api.vt.CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);
    (void)filter;

    api.vt.GetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo_binding);
    assert((GLuint)fbo_binding == out_fb);
    assert(api.vt.CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);

    ret = vlc_gl_filters_InitFramebuffers(filters);
    assert(ret == VLC_SUCCESS);
    GL_ASSERT_NOERROR(&api.vt);

    api.vt.GetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo_binding);
    assert((GLuint)fbo_binding == out_fb);
    assert(api.vt.CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);

    vlc_gl_filters_SetViewport(filters, 0, 0, 3, 3);
    GL_ASSERT_NOERROR(&api.vt);

    vlc_gl_filters_SetOutputSize(filters, 3, 3);
    GL_ASSERT_NOERROR(&api.vt);

    picture_t *picture = picture_NewFromFormat(&fmt);
    assert(picture != NULL);

    size_t size = picture->p[0].i_lines * picture->p[0].i_pitch / picture->p[0].i_pixel_pitch;
    for (size_t i=0; i < size; ++i)
        memcpy(&picture->p[0].p_pixels[i * 4], green, sizeof(green));

    if (multiview == MULTIVIEW_2D)
    {
        memcpy(&picture->p[0].p_pixels[0 * 4], red, sizeof(red));
        memcpy(&picture->p[0].p_pixels[2 * 4], blue, sizeof(blue));
    }
    else
        /* The left eye is red, the right one is green */
        for (int i = 0; i < 3 * 3; i++)
            memcpy(&picture->p[0].p_pixels[i / 3 * picture->p[0].i_pitch
                                           + i % 3 * 4], red, sizeof(red));

    ret = vlc_gl_filters_UpdatePicture(filters, picture);
    assert(ret == VLC_SUCCESS);
    GL_ASSERT_NOERROR(&api.vt);
    api.vt.GetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo_binding);
    assert((GLuint)fbo_binding == out_fb);

    ret = vlc_gl_filters_Draw(filters);
    assert(ret == VLC_SUCCESS);
    GL_ASSERT_NOERROR(&api.vt);
    api.vt.GetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo_binding);
    assert((GLuint)fbo_binding == out_fb);

    api.vt.Finish();
    GL_ASSERT_NOERROR(&api.vt);

    /* A filter can leave its framebuffer bound for reading. */
    api.vt.BindFramebuffer(GL_READ_FRAMEBUFFER, out_fb);

    /* Disable pixel packing to use glReadPixels. */
    api.vt.BindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    GL_ASSERT_NOERROR(&api.vt);

    uint8_t pixel[4];

    fprintf(stderr, "Results (vertically flipped):\n");
    for (size_t i = 0; i < 3; ++i)
    {
        for (size_t j = 0; j < 3; ++j)
        {
            api.vt.ReadPixels(j, i, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
            fprintf(stderr, "    %u:%u:%u:%u", pixel[0], pixel[1], pixel[2], pixel[3]);
        }
        fprintf(stderr, "\n");
    }

    for (size_t i = 0; i < points_count; ++i)
    {
        api.vt.ReadPixels(points[i].x, points[i].y, 1, 1, GL_RGBA,
                          GL_UNSIGNED_BYTE, &pixel);
        GL_ASSERT_NOERROR(&api.vt);
        assert(memcmp(pixel, points[i].color, sizeof(pixel)) == 0);
    }

    vlc_gl_filters_Delete(filters);
    GL_ASSERT_NOERROR(&api.vt);

    vlc_gl_interop_Delete(interop);
    GL_ASSERT_NOERROR(&api.vt);

    vlc_gl_ReleaseCurrent(gl);
    vlc_gl_Delete(gl);

    picture_Release(picture);
}

/* The renderer after another filter gets the layout of the source, unless a
 * renderer has already used it */
static void test_layout(vlc_gl_t *gl, const char *first, bool flat)
{
    int ret = vlc_gl_MakeCurrent(gl);
    assert(ret == VLC_SUCCESS);

    struct vlc_gl_api api;
    ret = vlc_gl_api_Init(&api, gl);
    assert(ret == VLC_SUCCESS);

    video_format_t fmt;
    video_format_Init(&fmt, VLC_CODEC_I420);
    video_format_Setup(&fmt, VLC_CODEC_I420, 96, 64, 96, 64, 1, 1);
    fmt.projection_mode = PROJECTION_MODE_CUBEMAP_LAYOUT_STANDARD;
    fmt.i_cubemap_padding = 2;
    fmt.multiview_mode = MULTIVIEW_STEREO_TB;

    struct vlc_gl_interop *interop = vlc_gl_interop_New(gl, NULL, &fmt);
    assert(interop != NULL);
    struct vlc_gl_filters *filters =
        vlc_gl_filters_New(gl, &api, interop, ORIENT_NORMAL);
    assert(filters != NULL);

    struct vlc_gl_filter *filter = vlc_gl_filters_Append(filters, first, NULL);
    assert(filter != NULL);
    struct vlc_gl_filter *renderer =
        vlc_gl_filters_Append(filters, "renderer", NULL);
    assert(renderer != NULL);
    ret = vlc_gl_filters_InitFramebuffers(filters);
    assert(ret == VLC_SUCCESS);

    /* A replaced renderer gets the same format as an appended one */
    for (int i = 0; i < 2; i++)
    {
        const video_format_t *fmt_in = &renderer->sampler->fmt_in;
        assert(fmt_in->i_chroma == VLC_CODEC_RGBA);
        if (flat)
        {
            assert(fmt_in->projection_mode == PROJECTION_MODE_RECTANGULAR);
            assert(fmt_in->multiview_mode == MULTIVIEW_2D);
        }
        else
        {
            assert(fmt_in->projection_mode == fmt.projection_mode);
            assert(fmt_in->i_cubemap_padding == fmt.i_cubemap_padding);
            assert(fmt_in->multiview_mode == fmt.multiview_mode);
        }

        renderer = vlc_gl_filters_Replace(filters, renderer, "renderer", NULL);
        assert(renderer != NULL);
    }
    GL_ASSERT_NOERROR(&api.vt);

    vlc_gl_filters_Delete(filters);
    vlc_gl_interop_Delete(interop);
    vlc_gl_ReleaseCurrent(gl);
}

int main( int argc, char **argv )
{
    (void)argc; (void)argv;
    test_init();

    const char * const vlc_argv[] = {
        "-vvv", "--aout=dummy", "--text-renderer=dummy",
    };

    libvlc_instance_t *vlc = libvlc_new(ARRAY_SIZE(vlc_argv), vlc_argv);
    vlc_object_t *root = &vlc->p_libvlc_int->obj;

    const char *cap =
        (VLC_TEST_OPENGL_API == VLC_OPENGL)     ? "opengl offscreen" :
        (VLC_TEST_OPENGL_API == VLC_OPENGL_ES2) ? "opengl es2 offscreen" :
        NULL;
    assert(cap != NULL);

    fprintf(stderr, "Looking for cap %s\n", cap);

    module_t **providers;
    size_t strict_matches;
    ssize_t provider_available = vlc_module_match(
            cap, NULL, false, &providers, &strict_matches);
    (void)strict_matches;
    free(providers);

    if (provider_available <= 0)
    {
        libvlc_release(vlc);
        return 77;
    }

    struct vlc_decoder_device *device =
        vlc_decoder_device_Create(root, NULL);
    vlc_gl_t *gl = vlc_gl_CreateOffscreen(
            root, device, 3, 3, VLC_TEST_OPENGL_API, NULL, NULL);
    if (device != NULL)
        vlc_decoder_device_Release(device);

    if (gl == NULL)
    {
        libvlc_release(vlc);
        return 77;
    }
    test_layout(gl, "draw", false);
    test_layout(gl, "renderer", true);
    vlc_gl_Delete(gl);

    struct test_point points_normal[] = {
        { 1, 1, green },
        { 0, 2, red },
        { 2, 2, blue },
    };
    test_opengl_offscreen(root, ORIENT_NORMAL, MULTIVIEW_2D, NULL, NULL,
                          points_normal, ARRAY_SIZE(points_normal));

    /* One eye is shown, with or without another filter: the left one, or the
     * one in the options of the renderer. The points are not next to the other
     * eye, that a filter can blend with. */
    struct test_point points_left_eye[] = {
        { 1, 1, red },
        { 0, 2, red },
    };
    struct test_point points_right_eye[] = {
        { 1, 1, green },
        { 2, 0, green },
    };
    static const config_chain_t right_eye = {
        .psz_name = (char *) "video-stereo-mode",
        .psz_value = (char *) "3", /* VIDEO_STEREO_OUTPUT_RIGHT_ONLY */
    };
    static const char *const first_filters[] = { NULL, "draw", "renderer" };
    for (size_t i = 0; i < ARRAY_SIZE(first_filters); i++)
    {
        test_opengl_offscreen(root, ORIENT_NORMAL, MULTIVIEW_STEREO_SBS,
                              first_filters[i], NULL,
                              points_left_eye, ARRAY_SIZE(points_left_eye));
        test_opengl_offscreen(root, ORIENT_NORMAL, MULTIVIEW_STEREO_TB,
                              first_filters[i], NULL,
                              points_left_eye, ARRAY_SIZE(points_left_eye));
        if (i == 2)
            continue; /* the first renderer has no option */
        test_opengl_offscreen(root, ORIENT_NORMAL, MULTIVIEW_STEREO_SBS,
                              first_filters[i], &right_eye,
                              points_right_eye, ARRAY_SIZE(points_right_eye));
        test_opengl_offscreen(root, ORIENT_NORMAL, MULTIVIEW_STEREO_TB,
                              first_filters[i], &right_eye,
                              points_right_eye, ARRAY_SIZE(points_right_eye));
    }

    struct test_point points_rotated_90[] = {
        { 1, 1, green },
        { 0, 0, red },
        { 0, 2, blue },
    };
    test_opengl_offscreen(root, ORIENT_ROTATED_90, MULTIVIEW_2D, NULL, NULL,
                          points_rotated_90, ARRAY_SIZE(points_rotated_90));

    struct test_point points_rotated_180[] = {
        { 1, 1, green },
        { 2, 0, red },
        { 0, 0, blue },
    };
    test_opengl_offscreen(root, ORIENT_ROTATED_180, MULTIVIEW_2D, NULL, NULL,
                          points_rotated_180, ARRAY_SIZE(points_rotated_180));

    struct test_point points_rotated_270[] = {
        { 1, 1, green },
        { 2, 2, red },
        { 2, 0, blue },
    };
    test_opengl_offscreen(root, ORIENT_ROTATED_270, MULTIVIEW_2D, NULL, NULL,
                          points_rotated_270, ARRAY_SIZE(points_rotated_270));

    struct test_point points_hflip[] = {
        { 1, 1, green },
        { 2, 2, red },
        { 0, 2, blue },
    };
    test_opengl_offscreen(root, ORIENT_HFLIPPED, MULTIVIEW_2D, NULL, NULL,
                          points_hflip, ARRAY_SIZE(points_hflip));

    struct test_point points_vflip[] = {
        { 1, 1, green },
        { 0, 0, red },
        { 2, 0, blue },
    };
    test_opengl_offscreen(root, ORIENT_VFLIPPED, MULTIVIEW_2D, NULL, NULL,
                          points_vflip, ARRAY_SIZE(points_vflip));

    struct test_point points_transposed[] = {
        { 1, 1, green },
        { 2, 0, red },
        { 2, 2, blue },
    };
    test_opengl_offscreen(root, ORIENT_TRANSPOSED, MULTIVIEW_2D, NULL, NULL,
                          points_transposed, ARRAY_SIZE(points_transposed));

    struct test_point points_antitransposed[] = {
        { 1, 1, green },
        { 0, 2, red },
        { 0, 0, blue },
    };
    test_opengl_offscreen(root, ORIENT_ANTI_TRANSPOSED, MULTIVIEW_2D, NULL, NULL,
                          points_antitransposed, ARRAY_SIZE(points_antitransposed));

    test_odd_size(root);

    libvlc_release(vlc);
    return 0;
}
