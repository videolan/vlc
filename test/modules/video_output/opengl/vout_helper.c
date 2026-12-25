/*****************************************************************************
 * vout_helper.c: test for the OpenGL display helper
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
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

/**
 * Draw a picture as the OpenGL displays do, in an offscreen context, with
 * the scaler and the stereo mode changes that rebuild the renderer.
 */

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#ifndef VLC_TEST_OPENGL_API
# error "Define VLC_TEST_OPENGL_API to the VLC_OPENGL API to use"
#endif

/* The sources of the display log with the name of a module */
#define MODULE_NAME test_opengl_vout_helper
#undef VLC_DYNAMIC_PLUGIN

#include "../../../libvlc/test.h"
#include "../../../../lib/libvlc_internal.h"
#include <vlc_common.h>
#include <vlc_plugin.h>         /* MODULE_STRING */
#include <vlc_codec.h>          /* vlc_decoder_device_Create */
#include <vlc_modules.h>        /* vlc_module_match */
#include <vlc_opengl.h>         /* vlc_gl_CreateOffscreen */
#include <vlc_picture.h>        /* picture_NewFromFormat */
#include <vlc_viewpoint.h>      /* vlc_viewpoint_init */

#include "../../../../modules/video_output/opengl/vout_helper.h"
#include "../../../../modules/video_output/opengl/gl_api.h"

static_assert(
    VLC_TEST_OPENGL_API == VLC_OPENGL ||
    VLC_TEST_OPENGL_API == VLC_OPENGL_ES2,
    "VLC_TEST_OPENGL_API must be assigned to VLC_OPENGL or VLC_OPENGL_ES2");

const char vlc_module_name[] = MODULE_STRING;

#define WIDTH   64
#define HEIGHT  32

enum color
{
    RED,
    BLUE,
};

struct test_case
{
    const char *name;
    video_multiview_mode_t multiview;   /* layout of the picture */
    video_orientation_t orientation;    /* orientation of the picture */
};

/* The OpenGL context, and the framebuffer where the display draws */
struct output
{
    vlc_gl_t          *gl;
    struct vlc_gl_api  api;
    GLuint             texture;
    GLuint             framebuffer;
};

/* The left half is red and the right half is blue, or the top and the bottom
 * ones: one color per eye. The picture is planar, to see a filter that reads
 * the planes of another format. */
static picture_t *NewPicture(const video_format_t *fmt)
{
    static const uint8_t red[] = { 81, 90, 240 };   /* Y, U, V */
    static const uint8_t blue[] = { 41, 240, 110 };

    picture_t *picture = picture_NewFromFormat(fmt);
    assert(picture != NULL);
    assert(picture->i_planes == 3);

    for (int i = 0; i < picture->i_planes; i++)
    {
        const plane_t *plane = &picture->p[i];
        for (int y = 0; y < plane->i_lines; y++)
        {
            uint8_t *line = &plane->p_pixels[y * plane->i_pitch];
            int red_pitch = plane->i_visible_pitch / 2;
            if (fmt->multiview_mode == MULTIVIEW_STEREO_TB)
                red_pitch = y < plane->i_visible_lines / 2 ? plane->i_pitch : 0;
            memset(line, blue[i], plane->i_pitch);
            memset(line, red[i], red_pitch);
        }
    }
    return picture;
}

static void CheckPixel(const opengl_vtable_t *vt, int x, int y,
                       enum color color)
{
    uint8_t pixel[4];
    vt->ReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    fprintf(stderr, "    %d,%d: %u:%u:%u\n", x, y, pixel[0], pixel[1], pixel[2]);

    /* The conversion from YUV is not exact */
    uint8_t bright = color == RED ? pixel[0] : pixel[2];
    uint8_t dark = color == RED ? pixel[2] : pixel[0];
    assert(bright > 180);
    assert(dark < 80);
    assert(pixel[1] < 80);
}

/* Check the middle of each quarter of the output */
static void CheckHalves(const opengl_vtable_t *vt, enum color left,
                        enum color right)
{
    for (int y = HEIGHT / 4; y < HEIGHT; y += HEIGHT / 2)
    {
        CheckPixel(vt, WIDTH / 4, y, left);
        CheckPixel(vt, WIDTH - WIDTH / 4, y, right);
    }
}

static void OpenOutput(struct output *out, vlc_object_t *root)
{
    struct vlc_decoder_device *device =
        vlc_decoder_device_Create(root, NULL);
    out->gl = vlc_gl_CreateOffscreen(
            root, device, WIDTH, HEIGHT, VLC_TEST_OPENGL_API, NULL, NULL);
    assert(out->gl != NULL);
    if (device != NULL)
        vlc_decoder_device_Release(device);

    int ret = vlc_gl_MakeCurrent(out->gl);
    assert(ret == VLC_SUCCESS);
    ret = vlc_gl_api_Init(&out->api, out->gl);
    assert(ret == VLC_SUCCESS);

    const opengl_vtable_t *vt = &out->api.vt;
    vt->GenTextures(1, &out->texture);
    vt->BindTexture(GL_TEXTURE_2D, out->texture);
    vt->TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, WIDTH, HEIGHT, 0, GL_RGBA,
                   GL_UNSIGNED_BYTE, NULL);
    vt->BindTexture(GL_TEXTURE_2D, 0);

    vt->GenFramebuffers(1, &out->framebuffer);
    vt->BindFramebuffer(GL_FRAMEBUFFER, out->framebuffer);
    vt->FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                             GL_TEXTURE_2D, out->texture, 0);
    assert(vt->CheckFramebufferStatus(GL_FRAMEBUFFER)
            == GL_FRAMEBUFFER_COMPLETE);
    GL_ASSERT_NOERROR(vt);
}

static void CloseOutput(struct output *out)
{
    vlc_gl_ReleaseCurrent(out->gl);
    vlc_gl_Delete(out->gl);
}

static vout_display_opengl_t *NewDisplay(struct output *out,
                                         video_format_t *fmt)
{
    vlc_viewpoint_t viewpoint;
    vlc_viewpoint_init(&viewpoint);

    vout_display_opengl_t *vgl =
        vout_display_opengl_New(fmt, NULL, out->gl, &viewpoint, NULL);
    assert(vgl != NULL);
    vout_display_opengl_SetOutputSize(vgl, WIDTH, HEIGHT);
    vout_display_opengl_Viewport(vgl, 0, 0, WIDTH, HEIGHT);

    /* Create the renderer again, like a change of view */
    int ret = vout_display_opengl_ChangeProjection(vgl, fmt->projection_mode);
    assert(ret == VLC_SUCCESS);
    return vgl;
}

/* Draw the picture and prepare to read the output */
static void Draw(vout_display_opengl_t *vgl, const struct output *out,
                 picture_t *picture)
{
    const opengl_vtable_t *vt = &out->api.vt;

    int ret = vout_display_opengl_Prepare(vgl, picture, NULL);
    assert(ret == VLC_SUCCESS);
    ret = vout_display_opengl_Display(vgl);
    assert(ret == VLC_SUCCESS);
    vt->Finish();

    /* A filter can leave its framebuffer bound for reading. */
    vt->BindFramebuffer(GL_READ_FRAMEBUFFER, out->framebuffer);
    /* Disable pixel packing to use glReadPixels. */
    vt->BindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    GL_ASSERT_NOERROR(vt);
}

static void test_display(vlc_object_t *root, const struct test_case *test,
                         int upscaler)
{
    fprintf(stderr, "%s, gl-upscaler=%d\n", test->name, upscaler);
    var_SetInteger(root, "gl-upscaler", upscaler);

    struct output out;
    OpenOutput(&out, root);
    const opengl_vtable_t *vt = &out.api.vt;

    video_format_t fmt;
    video_format_Init(&fmt, VLC_CODEC_I420);
    video_format_Setup(&fmt, VLC_CODEC_I420, WIDTH, HEIGHT, WIDTH, HEIGHT,
                       1, 1);
    fmt.multiview_mode = test->multiview;
    fmt.orientation = test->orientation;
    picture_t *picture = NewPicture(&fmt);
    vout_display_opengl_t *vgl = NewDisplay(&out, &fmt);

    Draw(vgl, &out, picture);
    if (test->multiview == MULTIVIEW_2D)
        CheckHalves(vt, RED, BLUE);
    else
    {
        /* The left eye is shown */
        CheckHalves(vt, RED, RED);

        int ret = vout_display_opengl_ChangeStereoMode(vgl,
                                            VIDEO_STEREO_OUTPUT_RIGHT_ONLY);
        assert(ret == VLC_SUCCESS);
        Draw(vgl, &out, picture);
        CheckHalves(vt, BLUE, BLUE);

        /* Both eyes are shown */
        ret = vout_display_opengl_ChangeStereoMode(vgl,
                                            VIDEO_STEREO_OUTPUT_SIDE_BY_SIDE);
        assert(ret == VLC_SUCCESS);
        Draw(vgl, &out, picture);
        if (test->multiview == MULTIVIEW_STEREO_SBS
         && test->orientation == ORIENT_NORMAL)
            CheckHalves(vt, RED, BLUE);
    }

    vout_display_opengl_Delete(vgl);
    video_format_Clean(&fmt);
    picture_Release(picture);
    CloseOutput(&out);
}

int main(void)
{
    test_init();

    const char * const vlc_argv[] = {
        "-vvv", "--aout=dummy", "--text-renderer=dummy",
    };

    libvlc_instance_t *vlc = libvlc_new(ARRAY_SIZE(vlc_argv), vlc_argv);
    assert(vlc != NULL);
    vlc_object_t *root = &vlc->p_libvlc_int->obj;

    const char *cap =
        (VLC_TEST_OPENGL_API == VLC_OPENGL)     ? "opengl offscreen" :
        (VLC_TEST_OPENGL_API == VLC_OPENGL_ES2) ? "opengl es2 offscreen" :
        NULL;
    assert(cap != NULL);

    module_t **providers;
    size_t strict_matches;
    ssize_t provider_available = vlc_module_match(
            cap, NULL, false, &providers, &strict_matches);
    (void)strict_matches;
    free(providers);

    struct vlc_decoder_device *device = vlc_decoder_device_Create(root, NULL);
    vlc_gl_t *gl = NULL;
    if (provider_available > 0)
        gl = vlc_gl_CreateOffscreen(root, device, WIDTH, HEIGHT,
                                    VLC_TEST_OPENGL_API, NULL, NULL);
    if (device != NULL)
        vlc_decoder_device_Release(device);

    if (gl == NULL)
    {
        libvlc_release(vlc);
        return 77;
    }
    vlc_gl_Delete(gl);

    /* The display reads its options from its OpenGL context */
    var_Create(root, "gl-upscaler", VLC_VAR_INTEGER);

    static const struct test_case tests[] = {
        { "flat", MULTIVIEW_2D, ORIENT_NORMAL },
        { "side by side", MULTIVIEW_STEREO_SBS, ORIENT_NORMAL },
        { "side by side, 90", MULTIVIEW_STEREO_SBS, ORIENT_ROTATED_90 },
        { "side by side, 180", MULTIVIEW_STEREO_SBS, ORIENT_ROTATED_180 },
        { "top-bottom", MULTIVIEW_STEREO_TB, ORIENT_NORMAL },
        { "top-bottom, 90", MULTIVIEW_STEREO_TB, ORIENT_ROTATED_90 },
        { "top-bottom, 180", MULTIVIEW_STEREO_TB, ORIENT_ROTATED_180 },
    };
    for (size_t i = 0; i < ARRAY_SIZE(tests); i++)
    {
        test_display(root, &tests[i], 0);
        /* Without a usable libplacebo, the scaler is ignored */
        test_display(root, &tests[i], 1);
    }

    var_Destroy(root, "gl-upscaler");
    libvlc_release(vlc);
    return 0;
}
