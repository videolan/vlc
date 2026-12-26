// SPDX-License-Identifier: LGPL-2.1-or-later
/*****************************************************************************
 * lifecycle.c: player lifecycle test
 *****************************************************************************
 * Copyright (C) 2018-2025 VLC authors and VideoLAN
 *****************************************************************************/

#include "common.h"

static void
test_delete_while_playback(vlc_object_t *obj, bool start)
{
    test_log("delete_while_playback (start: %d)\n", start);
    vlc_player_t *player = vlc_player_New(obj, VLC_PLAYER_LOCK_NORMAL);

    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(10));
    input_item_t *media = create_mock_media("media1", &params);
    assert(media);

    vlc_player_Lock(player);
    int ret = vlc_player_SetCurrentMedia(player, media);
    assert(ret == VLC_SUCCESS);
    input_item_Release(media);

    if (start)
    {
        ret = vlc_player_Start(player);
        assert(ret == VLC_SUCCESS);
    }

    vlc_player_Unlock(player);

    vlc_player_Delete(player);
}

static void
restart_on_state_changed(vlc_player_t *player, enum vlc_player_state state,
                         void *data)
{
    input_item_t **next = data;

    if (state == VLC_PLAYER_STATE_STOPPING && *next != NULL)
    {
        vlc_player_SetCurrentMedia(player, *next);
        vlc_player_Start(player);
        *next = NULL;
    }
}

/* Stop a media before its start, in the STOPPING state of the previous one */
static void
test_stop_after_restart(struct ctx *ctx)
{
    test_log("stop_after_restart\n");

    static const struct vlc_player_cbs cbs = {
        .on_state_changed = restart_on_state_changed,
    };
    vlc_player_t *player = ctx->player;
    const vec_on_state_changed *states = &ctx->report.on_state_changed;
    const vec_on_current_media_changed *medias =
        &ctx->report.on_current_media_changed;

    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(10));
    input_item_t *media1 = player_create_mock_media(ctx, "media1", &params);
    input_item_t *media2 = player_create_mock_media(ctx, "media2", &params);

    input_item_t *next = NULL;
    vlc_player_listener_id *listener =
        vlc_player_AddListener(player, &cbs, &next);
    assert(listener != NULL);

    /* Try again when the second input starts before the stop */
    for (bool stopped_early = false; !stopped_early;)
    {
        vlc_player_SetCurrentMedia(player, media1);
        player_start(ctx);
        wait_state(ctx, VLC_PLAYER_STATE_PLAYING);

        next = media2;
        vlc_player_Stop(player);
        while (VEC_LAST(medias) != media2)
            vlc_player_CondWait(player, &ctx->wait);

        vlc_player_Stop(player);
        wait_state(ctx, VLC_PLAYER_STATE_STOPPED);

        size_t stopping_count = 0;
        for (size_t i = 0; i < states->size; i++)
        {
            assert(i == 0 || states->data[i] != states->data[i - 1]);
            if (states->data[i] == VLC_PLAYER_STATE_STOPPING)
                stopping_count++;
        }
        stopped_early = stopping_count == 1;
        ctx_reset(ctx);
    }

    vlc_player_RemoveListener(player, listener);
    input_item_Release(media1);
    input_item_Release(media2);
}

struct replace_ctx
{
    vlc_cond_t wait;
    bool stopping;
};

static void
replace_on_stopping_current_media(vlc_player_t *player, input_item_t *media,
                                  enum vlc_player_media_stopping_reason reason,
                                  void *data)
{
    struct replace_ctx *replace = data;
    replace->stopping = true;
    vlc_cond_signal(&replace->wait);
    (void) player; (void) media; (void) reason;
}

/* Replace a media before its start, and stop before the next one is opened */
static void
test_stop_after_replace(struct ctx *ctx)
{
    test_log("stop_after_replace\n");

    static const struct vlc_player_cbs cbs = {
        .on_stopping_current_media = replace_on_stopping_current_media,
    };
    vlc_player_t *player = ctx->player;
    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(10));
    input_item_t *media1 = player_create_mock_media(ctx, "media1", &params);
    input_item_t *media2 = player_create_mock_media(ctx, "media2", &params);

    struct replace_ctx replace = { .stopping = false };
    vlc_cond_init(&replace.wait);
    vlc_player_listener_id *listener =
        vlc_player_AddListener(player, &cbs, &replace);
    assert(listener != NULL);

    vlc_player_SetCurrentMedia(player, media1);
    player_start(ctx);
    vlc_player_SetCurrentMedia(player, media2);
    while (!replace.stopping)
        vlc_player_CondWait(player, &replace.wait);
    vlc_player_Stop(player);

    vlc_player_RemoveListener(player, listener);
    input_item_Release(media1);
    input_item_Release(media2);
}

int
main(void)
{
    test_init();

    libvlc_instance_t *dummy = libvlc_new(0, NULL);
    assert(dummy != NULL);

    test_delete_while_playback(VLC_OBJECT(dummy->p_libvlc_int), true);
    test_delete_while_playback(VLC_OBJECT(dummy->p_libvlc_int), false);

    libvlc_release(dummy);

    struct ctx ctx;
    ctx_init(&ctx, DISABLE_VIDEO | DISABLE_AUDIO);
    test_stop_after_restart(&ctx);
    ctx_destroy(&ctx);

    /* The stop can be too late to be between the two medias */
    for (int i = 0; i < 20; i++)
    {
        ctx_init(&ctx, DISABLE_VIDEO | DISABLE_AUDIO);
        test_stop_after_replace(&ctx);
        ctx_reset(&ctx);
        ctx_destroy(&ctx);
    }
    return 0;
}
