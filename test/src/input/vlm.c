// SPDX-License-Identifier: LGPL-2.1-or-later
/*****************************************************************************
 * vlm.c: test for the VideoLAN manager
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

/* Builtin module for the inputs */
#define MODULE_NAME test_vlm
#undef VLC_DYNAMIC_PLUGIN

#include "../../libvlc/test.h"
#include "../../../lib/libvlc_internal.h"

#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_access.h>
#include <vlc_demux.h>
#include <vlc_vlm.h>

const char vlc_module_name[] = MODULE_STRING;

/*
 * Inputs, each one posts its semaphore when opened:
 *  - vlmtest://endless: never ends
 *  - vlmtest://end:     ends immediately
 *  - vlmtest://gate:    ends when the gate is open
 *  - vlmtest://error:   fails immediately, held before its end
 *  - vlmtest://missing: fails to open
 *  - vlmtest://slow:    held in its opening, then fails to open
 */
enum input_type
{
    INPUT_ENDLESS,
    INPUT_END,
    INPUT_GATE,
    INPUT_ERROR,
    INPUT_MISSING,
    INPUT_SLOW,
};

static const char *const input_names[] = {
    [INPUT_ENDLESS] = "endless",
    [INPUT_END] = "end",
    [INPUT_GATE] = "gate",
    [INPUT_ERROR] = "error",
    [INPUT_MISSING] = "missing",
    [INPUT_SLOW] = "slow",
};

static vlc_sem_t opened[ARRAY_SIZE(input_names)];
static atomic_bool gate;

/* Hold an input, to send commands in the meantime */
static atomic_bool hold;
static vlc_sem_t held;
static vlc_sem_t released;

static void hold_input(void)
{
    vlc_sem_post(&held);
    vlc_sem_wait(&released);
}

struct demux_sys
{
    enum input_type type;
    vlc_tick_t pcr;
    bool failed;
};

static int Demux(demux_t *demux)
{
    struct demux_sys *sys = demux->p_sys;

    if (sys->type == INPUT_END ||
        (sys->type == INPUT_GATE && atomic_load(&gate)))
        return VLC_DEMUXER_EOF;
    if (sys->type == INPUT_ERROR)
    {
        sys->failed = true;
        return VLC_DEMUXER_EGENERIC;
    }

    /* The input needs a clock to end its buffering, and to be paused */
    es_out_SetPCR(demux->out, sys->pcr);
    sys->pcr += VLC_TICK_FROM_MS(10);

    if (atomic_exchange(&hold, false))
        hold_input();
    return VLC_DEMUXER_SUCCESS;
}

static int Control(demux_t *demux, int query, va_list args)
{
    struct demux_sys *sys = demux->p_sys;

    switch (query)
    {
        case DEMUX_GET_POSITION:
            /* The player got the error, but not the end of the input */
            if (sys->failed)
            {
                sys->failed = false;
                hold_input();
            }
            return VLC_EGENERIC;
        case DEMUX_CAN_PAUSE:
        case DEMUX_CAN_CONTROL_PACE:
            *va_arg(args, bool *) = true;
            return VLC_SUCCESS;
        case DEMUX_CAN_SEEK:
            *va_arg(args, bool *) = false;
            return VLC_SUCCESS;
        case DEMUX_SET_PAUSE_STATE:
            return VLC_SUCCESS;
        case DEMUX_GET_PTS_DELAY:
            /* Large enough to never buffer again, which postpones the pauses */
            *va_arg(args, vlc_tick_t *) = VLC_TICK_FROM_MS(300);
            return VLC_SUCCESS;
        default:
            return VLC_EGENERIC;
    }
}

static int Open(vlc_object_t *obj)
{
    demux_t *demux = (demux_t *)obj;

    for (size_t i = 0; i < ARRAY_SIZE(input_names); i++)
    {
        if (strcmp(demux->psz_location, input_names[i]) != 0)
            continue;

        /* Nothing from the previous input */
        input_item_t *item = demux->p_input_item;
        assert(input_item_GetDuration(item) == INPUT_DURATION_UNSET);
        input_item_SetDuration(item, VLC_TICK_FROM_SEC(1));

        if (i == INPUT_SLOW)
        {
            hold_input();

            /* The item is not the one of the next input */
            char *uri = input_item_GetURI(demux->p_input_item);
            assert(strcmp(uri, "vlmtest://slow") == 0);
            free(uri);
        }
        if (i == INPUT_SLOW || i == INPUT_MISSING)
        {
            vlc_sem_post(&opened[i]);
            return VLC_EGENERIC;
        }

        struct demux_sys *sys = vlc_obj_malloc(obj, sizeof(*sys));
        assert(sys != NULL);
        sys->type = i;
        sys->pcr = VLC_TICK_0;
        sys->failed = false;
        demux->p_sys = sys;
        demux->pf_demux = Demux;
        demux->pf_control = Control;
        vlc_sem_post(&opened[i]);
        return VLC_SUCCESS;
    }
    return VLC_EGENERIC;
}

vlc_module_begin()
    set_capability("access", 0)
    set_callback(Open)
    add_shortcut("vlmtest")
vlc_module_end()

VLC_EXPORT const vlc_plugin_cb vlc_static_modules[] = {
    VLC_SYMBOL(vlc_entry),
    NULL
};

static void command(vlm_t *vlm, const char *cmd)
{
    vlm_message_t *msg = NULL;

    test_log("> %s\n", cmd);
    int ret = vlm_ExecuteCommand(vlm, cmd, &msg);
    assert(ret == VLC_SUCCESS);
    /* The value is the error */
    assert(msg != NULL && msg->psz_value == NULL);
    vlm_MessageDelete(msg);
}

static const vlm_message_t *find(const vlm_message_t *msg, const char *name)
{
    if (strcmp(msg->psz_name, name) == 0)
        return msg;

    for (int i = 0; i < msg->i_child; i++)
    {
        const vlm_message_t *found = find(msg->child[i], name);
        if (found != NULL)
            return found;
    }
    return NULL;
}

/* Wait for the state of the instance, or for its removal if state is NULL */
static void wait_state(vlm_t *vlm, const char *media, const char *state)
{
    char cmd[32];
    snprintf(cmd, sizeof(cmd), "show %s", media);

    for (bool reached = false; !reached;)
    {
        vlm_message_t *msg = NULL;
        int ret = vlm_ExecuteCommand(vlm, cmd, &msg);
        assert(ret == VLC_SUCCESS);

        const vlm_message_t *current = find(msg, "state");
        if (state == NULL)
            reached = current == NULL;
        else
            reached = current != NULL && strcmp(current->psz_value, state) == 0;
        vlm_MessageDelete(msg);

        if (!reached)
            vlc_tick_wait(vlc_tick_now() + VLC_TICK_FROM_MS(10));
    }
}

struct events
{
    char name[16];      /* last media */
    unsigned end_count; /* ends and errors */
};

static int on_event(vlc_object_t *obj, const char *var, vlc_value_t old,
                    vlc_value_t cur, void *data)
{
    const vlm_event_t *event = cur.p_address;
    struct events *events = data;

    if (event->i_type == VLM_EVENT_MEDIA_INSTANCE_STATE)
    {
        snprintf(events->name, sizeof(events->name), "%s", event->psz_name);
        if (event->input_state == VLM_END_S || event->input_state == VLM_ERROR_S)
            events->end_count++;
    }
    (void) obj; (void) var; (void) old;
    return VLC_SUCCESS;
}

static void test_pause(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled input vlmtest://gate");
    command(vlm, "control m play");
    vlc_sem_wait(&opened[INPUT_GATE]);
    wait_state(vlm, "m", "playing");

    /* Already playing */
    command(vlm, "control m play");
    wait_state(vlm, "m", "playing");

    command(vlm, "control m pause");
    wait_state(vlm, "m", "paused");

    command(vlm, "control m play");
    wait_state(vlm, "m", "playing");

    /* Play again before the pause is processed */
    atomic_store(&hold, true);
    vlc_sem_wait(&held);
    command(vlm, "control m pause");
    command(vlm, "control m play");
    atomic_store(&gate, true);
    vlc_sem_post(&released);
    wait_state(vlm, "m", NULL);

    /* Resumed, not opened again */
    assert(vlc_sem_trywait(&opened[INPUT_GATE]) != 0);
}

static void test_end(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled input vlmtest://end "
                 "input vlmtest://end");
    command(vlm, "control m play");
    vlc_sem_wait(&opened[INPUT_END]);
    vlc_sem_wait(&opened[INPUT_END]);
    wait_state(vlm, "m", NULL);
    assert(vlc_sem_trywait(&opened[INPUT_END]) != 0);
}

static void test_loop_one(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled loop input vlmtest://end");
    command(vlm, "control m play");
    for (int i = 0; i < 3; i++)
        vlc_sem_wait(&opened[INPUT_END]);
    command(vlm, "control m stop");
    wait_state(vlm, "m", NULL);
}

static void test_loop_all(vlm_t *vlm)
{
    atomic_store(&gate, true);
    command(vlm, "new m broadcast enabled loop input vlmtest://end "
                 "input vlmtest://gate");
    command(vlm, "control m play");
    for (int i = 0; i < 2; i++)
    {
        vlc_sem_wait(&opened[INPUT_END]);
        vlc_sem_wait(&opened[INPUT_GATE]);
    }
    command(vlm, "control m stop");
    wait_state(vlm, "m", NULL);
}

static void test_loop_error(vlm_t *vlm)
{
    const vlc_tick_t start = vlc_tick_now();

    command(vlm, "new m broadcast enabled loop input vlmtest://missing");
    command(vlm, "control m play");
    for (int i = 0; i < 4; i++)
        vlc_sem_wait(&opened[INPUT_MISSING]);
    /* 100 + 200 + 400 ms */
    assert(vlc_tick_now() - start >= VLC_TICK_FROM_MS(700));

    /* The commands don't wait */
    command(vlm, "control m stop");
    wait_state(vlm, "m", NULL);
}

static void check_index(vlm_t *vlm, const char *index)
{
    vlm_message_t *msg = NULL;
    int ret = vlm_ExecuteCommand(vlm, "show m", &msg);
    assert(ret == VLC_SUCCESS);

    const vlm_message_t *current = find(msg, "playlistindex");
    assert(current != NULL && strcmp(current->psz_value, index) == 0);
    vlm_MessageDelete(msg);
}

/* The thread checks the medias in order: once the last one is removed, the
 * others are checked */
static void sync_manager(vlm_t *vlm)
{
    command(vlm, "new sync broadcast enabled input vlmtest://end");
    command(vlm, "control sync play");
    wait_state(vlm, "sync", NULL);
    command(vlm, "del sync");
}

/* Changing the input is not the end of the old one */
static void test_switch(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled input vlmtest://gate "
                 "input vlmtest://endless input vlmtest://endless");
    command(vlm, "control m play");
    vlc_sem_wait(&opened[INPUT_GATE]);
    wait_state(vlm, "m", "playing");

    command(vlm, "control m play 2");
    vlc_sem_wait(&opened[INPUT_ENDLESS]);

    sync_manager(vlm);
    check_index(vlm, "2");
    wait_state(vlm, "m", "playing");
}

/* Same, while the old input is opening */
static void test_switch_opening(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled input vlmtest://slow "
                 "input vlmtest://endless");
    command(vlm, "control m play");
    vlc_sem_wait(&held);
    command(vlm, "control m play 2");
    vlc_sem_post(&released);

    vlc_sem_wait(&opened[INPUT_ENDLESS]);
    wait_state(vlm, "m", "playing");
    check_index(vlm, "2");
}

/* Same, when the old input just failed */
static void test_switch_error(vlm_t *vlm)
{
    struct events events;
    var_AddCallback((vlc_object_t *)vlm, "intf-event", on_event, &events);

    /* Try until the input is replaced before the player handles its end */
    for (bool replaced = false; !replaced;)
    {
        events.end_count = 0;
        command(vlm, "new m broadcast enabled input vlmtest://error "
                     "input vlmtest://endless input vlmtest://endless");
        command(vlm, "control m play");
        vlc_sem_wait(&held);

        command(vlm, "control m play 2");
        vlc_sem_post(&released);
        vlc_sem_wait(&opened[INPUT_ENDLESS]);
        replaced = events.end_count == 0;

        sync_manager(vlm);
        check_index(vlm, "2");
        command(vlm, "del m");
    }

    var_DelCallback((vlc_object_t *)vlm, "intf-event", on_event, &events);
}

static void test_rename(vlm_t *vlm)
{
    struct events events = { .name = "" };

    command(vlm, "new m broadcast enabled input vlmtest://endless");
    command(vlm, "control m play");
    wait_state(vlm, "m", "playing");

    int64_t id;
    vlm_media_t *media;
    int ret = vlm_Control(vlm, VLM_GET_MEDIA_ID, "m", &id);
    assert(ret == VLC_SUCCESS);
    ret = vlm_Control(vlm, VLM_GET_MEDIA, id, &media);
    assert(ret == VLC_SUCCESS);
    free(media->psz_name);
    media->psz_name = strdup("renamed");
    assert(media->psz_name != NULL);

    command(vlm, "control m pause");
    ret = vlm_Control(vlm, VLM_CHANGE_MEDIA, media);
    assert(ret == VLC_SUCCESS);
    vlm_media_Delete(media);
    wait_state(vlm, "renamed", "paused");

    /* Events with the new name */
    var_AddCallback((vlc_object_t *)vlm, "intf-event", on_event, &events);
    command(vlm, "control renamed play");
    wait_state(vlm, "renamed", "playing");
    var_DelCallback((vlc_object_t *)vlm, "intf-event", on_event, &events);
    assert(strcmp(events.name, "renamed") == 0);
}

/* No next input for a disabled media */
static void test_disable(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled loop input vlmtest://gate");
    command(vlm, "control m play");
    vlc_sem_wait(&opened[INPUT_GATE]);
    command(vlm, "setup m disabled");
    atomic_store(&gate, true);
    wait_state(vlm, "m", NULL);
}

static void play_gates(vlm_t *vlm)
{
    enum { COUNT = 16 };
    char cmd[80];

    for (int i = 0; i < COUNT; i++)
    {
        snprintf(cmd, sizeof(cmd),
                 "new m%d broadcast enabled input vlmtest://gate", i);
        command(vlm, cmd);
        snprintf(cmd, sizeof(cmd), "control m%d play", i);
        command(vlm, cmd);
    }
    for (int i = 0; i < COUNT; i++)
        vlc_sem_wait(&opened[INPUT_GATE]);
}

/* Commands while the inputs end */
static void test_concurrent_end(vlm_t *vlm)
{
    play_gates(vlm);

    atomic_store(&gate, true);
    for (bool done = false; !done;)
    {
        vlm_message_t *msg = NULL;
        int ret = vlm_ExecuteCommand(vlm, "show media", &msg);
        assert(ret == VLC_SUCCESS);
        done = find(msg, "instance") == NULL;
        vlm_MessageDelete(msg);
    }
}

static void test_two_medias(vlm_t *vlm)
{
    command(vlm, "new m broadcast enabled input vlmtest://endless");
    command(vlm, "new n broadcast enabled input vlmtest://gate");
    command(vlm, "control m play");
    command(vlm, "control n play");
    wait_state(vlm, "m", "playing");
    wait_state(vlm, "n", "playing");

    atomic_store(&gate, true);
    wait_state(vlm, "n", NULL);
    wait_state(vlm, "m", "playing");
}

/* Delete the VLM while the inputs end */
static void test_delete(libvlc_int_t *libvlc)
{
    for (int i = 0; i < 10; i++)
    {
        vlm_t *vlm = vlm_New(libvlc, NULL);
        assert(vlm != NULL);

        atomic_store(&gate, false);
        play_gates(vlm);
        atomic_store(&gate, true);
        vlm_Delete(vlm);
    }
}

static const struct
{
    const char *name;
    void (*run)(vlm_t *);
} tests[] = {
    { "pause", test_pause },
    { "end", test_end },
    { "loop_one", test_loop_one },
    { "loop_all", test_loop_all },
    { "loop_error", test_loop_error },
    { "switch", test_switch },
    { "switch_opening", test_switch_opening },
    { "switch_error", test_switch_error },
    { "rename", test_rename },
    { "disable", test_disable },
    { "concurrent_end", test_concurrent_end },
    { "two_medias", test_two_medias },
};

/* Optional argument: the only test to run */
int main(int argc, char *argv[])
{
    test_init();

    const char *only = argc > 1 ? argv[1] : NULL;
    const char *const args[] = {
        "-v", "--ignore-config", "--no-media-library", "--vout=dummy",
        "--aout=dummy", "--stats-min-report-interval=0",
    };
    libvlc_instance_t *vlc = libvlc_new(ARRAY_SIZE(args), args);
    assert(vlc != NULL);
    libvlc_int_t *libvlc = vlc->p_libvlc_int;

    for (size_t i = 0; i < ARRAY_SIZE(tests); i++)
    {
        if (only != NULL && strcmp(only, tests[i].name) != 0)
            continue;

        test_log("%s\n", tests[i].name);
        for (size_t j = 0; j < ARRAY_SIZE(opened); j++)
            vlc_sem_init(&opened[j], 0);
        vlc_sem_init(&held, 0);
        vlc_sem_init(&released, 0);
        atomic_store(&hold, false);
        atomic_store(&gate, false);

        vlm_t *vlm = vlm_New(libvlc, NULL);
        assert(vlm != NULL);
        tests[i].run(vlm);
        vlm_Delete(vlm);
    }

    if (only == NULL || strcmp(only, "delete") == 0)
    {
        test_log("delete\n");
        for (size_t j = 0; j < ARRAY_SIZE(opened); j++)
            vlc_sem_init(&opened[j], 0);
        test_delete(libvlc);
    }

    libvlc_release(vlc);
    return 0;
}
