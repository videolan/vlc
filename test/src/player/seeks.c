// SPDX-License-Identifier: LGPL-2.1-or-later
/*****************************************************************************
 * seeks.c: seeks player test
 *****************************************************************************
 * Copyright (C) 2018-2025 VLC authors and VideoLAN
 *****************************************************************************/

#include "common.h"
#include "timers.h"

static void
test_seeks(struct ctx *ctx)
{
    test_log("seeks\n");
    vlc_player_t *player = ctx->player;

    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(10));
    player_set_current_mock_media(ctx, "media1", &params, false);

    /* only the last one will be taken into account before start */
    vlc_player_SetTimeFast(player, 0);
    vlc_player_SetTimeFast(player, VLC_TICK_FROM_SEC(100));
    vlc_player_SetTimeFast(player, 10);

    vlc_tick_t seek_time = VLC_TICK_FROM_SEC(5);
    vlc_player_SetTimeFast(player, seek_time);
    player_start(ctx);

    {
        vec_on_position_changed *vec = &ctx->report.on_position_changed;
        while (vec->size == 0)
            vlc_player_CondWait(player, &ctx->wait);

        assert(VEC_LAST(vec).time >= seek_time);
        assert_position(ctx, &VEC_LAST(vec));

        vlc_tick_t last_time = VEC_LAST(vec).time;

        vlc_tick_t jump_time = -VLC_TICK_FROM_SEC(2);
        vlc_player_JumpTime(player, jump_time);

        while (VEC_LAST(vec).time >= last_time)
            vlc_player_CondWait(player, &ctx->wait);

        assert(VEC_LAST(vec).time >= last_time + jump_time);
        assert_position(ctx, &VEC_LAST(vec));
    }

    vlc_player_SetPosition(player, 1.0f);

    test_prestop(ctx);

    wait_state(ctx, VLC_PLAYER_STATE_STOPPED);
    assert_normal_state(ctx);

    test_end(ctx);
}

static void
test_seek_paused(struct ctx *ctx)
{
    test_log("seek_paused\n");
    vlc_player_t *player = ctx->player;

    /* Disabled by default in the player tests */
    int ret = var_SetBool(ctx->vlc->p_libvlc_int, "drop-late-frames", true);
    assert(ret == VLC_SUCCESS);

    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(10));
    params.track_count[AUDIO_ES] = 0;
    params.track_count[SPU_ES] = 0;
    /* No buffering: the decoder forces the first picture received there */
    params.pts_delay = 0;
    player_set_current_mock_media(ctx, "media1", &params, false);

    struct timer_state timer;
    player_add_timer(player, &timer, true, VLC_TICK_INVALID);

    vlc_player_SetStartPaused(player, true);
    player_start(ctx);
    wait_state(ctx, VLC_PLAYER_STATE_PAUSED);

    /* Longer than the delays of the clock and of a frame */
    vlc_player_Unlock(player);
    vlc_tick_sleep(VLC_TICK_FROM_MS(200));
    vlc_player_Lock(player);

    for (unsigned seconds = 1; seconds <= 5; ++seconds)
    {
        vlc_player_SetTime(player, VLC_TICK_FROM_SEC(seconds));

        /* The SMPTE timer only follows the displayed pictures */
        struct report_timer report;
        do
            report = wait_timer_report(player, &timer, REPORT_TIMER_TC);
        while (report.tc.seconds != seconds);
    }
    /* Nobody requested a next-frame */
    assert(ctx->report.on_next_frame_status.size == 0);

    test_end(ctx);
    player_remove_timer(player, &timer);
}

static void
test_seek_paused_time(struct ctx *ctx)
{
    test_log("seek_paused_time\n");
    vlc_player_t *player = ctx->player;

    /* Contrary to the video, the audio outputs nothing while paused */
    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(10));
    params.track_count[VIDEO_ES] = 0;
    params.track_count[SPU_ES] = 0;
    player_set_current_mock_media(ctx, "media1", &params, false);

    struct timer_state timer;
    player_add_timer(player, &timer, false, VLC_TICK_INVALID);

    player_start(ctx);
    while (ctx->report.on_aout_first_pts.size == 0)
        vlc_player_CondWait(player, &ctx->wait);
    vlc_player_Pause(player);
    wait_state(ctx, VLC_PLAYER_STATE_PAUSED);

    for (unsigned seconds = 1; seconds <= 5; ++seconds)
    {
        const vlc_tick_t time = VLC_TICK_FROM_SEC(seconds);
        vlc_player_SetTime(player, time);

        struct report_timer report;
        do
            report = wait_timer_report(player, &timer, REPORT_TIMER_SEEK);
        while (!report.seek.finished);

        /* The input may give its time, after the buffering */
        const vlc_tick_t max_time = time + params.pts_delay;
        assert(vlc_player_GetTime(player) >= time);
        assert(vlc_player_GetTime(player) <= max_time);
        assert(vlc_player_GetPosition(player) >= time / (double) params.length);
        assert(vlc_player_GetPosition(player) <= max_time / (double) params.length);
    }

    test_end(ctx);
    player_remove_timer(player, &timer);
}

static void
test_chapter_paused(struct ctx *ctx)
{
    test_log("chapter_paused\n");
    vlc_player_t *player = ctx->player;

    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(100));
    params.title_count = 1;
    params.chapter_count = 100;
    player_set_current_mock_media(ctx, "media1", &params, false);

    vlc_player_SetStartPaused(player, true);
    player_start(ctx);
    wait_state(ctx, VLC_PLAYER_STATE_PAUSED);

    vec_on_buffering_changed *buffering = &ctx->report.on_buffering_changed;
    while (buffering->size == 0 || VEC_LAST(buffering) != 1.0f)
        vlc_player_CondWait(player, &ctx->wait);

    vlc_player_title_list *titles = vlc_player_GetTitleList(player);
    assert(titles != NULL);
    const struct vlc_player_title *title =
        vlc_player_title_list_GetAt(titles, 0);

    static const size_t chapters[] = { 50, 20 };
    for (size_t i = 0; i < ARRAY_SIZE(chapters); ++i)
    {
        const vlc_tick_t time = title->chapters[chapters[i]].time;
        vlc_player_SelectChapter(player, title, chapters[i]);

        vec_on_position_changed *vec = &ctx->report.on_position_changed;
        while (vec->size == 0 || VEC_LAST(vec).time < time ||
               VEC_LAST(vec).time > time + params.pts_delay)
            vlc_player_CondWait(player, &ctx->wait);
        assert_position(ctx, &VEC_LAST(vec));
    }

    test_end(ctx);
}

static void
test_next_chapter_paused(struct ctx *ctx)
{
    test_log("next_chapter_paused\n");
    vlc_player_t *player = ctx->player;

    struct media_params params = DEFAULT_MEDIA_PARAMS(VLC_TICK_FROM_SEC(100));
    params.track_count[VIDEO_ES] = 0;
    params.track_count[SPU_ES] = 0;
    params.title_count = 1;
    params.chapter_count = 10;
    player_set_current_mock_media(ctx, "media1", &params, false);

    player_start(ctx);
    while (ctx->report.on_aout_first_pts.size == 0)
        vlc_player_CondWait(player, &ctx->wait);
    vlc_player_Pause(player);
    wait_state(ctx, VLC_PLAYER_STATE_PAUSED);

    /* The second one is requested before the player knows the first one */
    vlc_player_SelectNextChapter(player);
    vlc_player_SelectNextChapter(player);

    const vlc_tick_t time = VLC_TICK_FROM_SEC(20);
    vec_on_position_changed *vec = &ctx->report.on_position_changed;
    while (vec->size == 0 || VEC_LAST(vec).time < time)
        vlc_player_CondWait(player, &ctx->wait);
    assert(vlc_player_GetTime(player) >= time);
    assert(vlc_player_GetTime(player) <= time + params.pts_delay);

    test_end(ctx);
}

int
main(void)
{
    struct ctx ctx;
    ctx_init(&ctx, 0);
    test_seeks(&ctx);
    ctx_destroy(&ctx);
    ctx_init(&ctx, 0);
    test_seek_paused(&ctx);
    test_seek_paused_time(&ctx);
    test_chapter_paused(&ctx);
    test_next_chapter_paused(&ctx);
    ctx_destroy(&ctx);
    return 0;
}
