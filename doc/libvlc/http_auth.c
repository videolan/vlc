/*****************************************************************************
 * http_auth.c:  libvlc HTTP bearer token sample usage
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * Author: Felix Paul Kühne <fkuehne # videolan.org>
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

/*
 * Program usage:
 *   Usage: <origin> <library token> <live token> <MRL>
 *
 * The origin hosts two services, each accepting only the tokens issued by
 * its own authorization server, and challenging with:
 *
 *   /library/  WWW-Authenticate: Bearer realm="library", scope="read"
 *   /offline/  WWW-Authenticate: Bearer realm="library", scope="read download"
 *   /live/     WWW-Authenticate: Bearer realm="live", scope="read"
 *
 * Example:
 *   ./doc/samples_libvlc_http_auth https://media.example.com \
 *       "$LIBRARY_TOKEN" "$LIVE_TOKEN" \
 *       https://media.example.com/live/news.ts
 */

#include <stdio.h>
#include <stdlib.h>
#include <semaphore.h>

#include <vlc/vlc.h>

static void
on_parsed(void *opaque, libvlc_parser_task *task,
          libvlc_parser_status_t status)
{
    puts(status == libvlc_parser_status_done ? "done" : "failed");
    sem_post(opaque);
    libvlc_parser_task_release(task);
}

static const struct libvlc_parser_cbs cbs = {
    .version = 0,
    .on_parsed = on_parsed,
};

int
main(int argc, const char **argv)
{
    if (argc != 5)
    {
        fprintf(stderr, "Usage: %s <origin> <library token> <live token> "
                        "<MRL>\n", argv[0]);
        return EXIT_FAILURE;
    }

    libvlc_instance_t *inst = libvlc_new(0, NULL);
    if (inst == NULL)
        return EXIT_FAILURE;

    /* One token granted several scopes satisfies a challenge for any subset
     * of them. */
    static const char *const library_scopes[] = { "read", "download" };
    libvlc_add_http_auth_token(inst, argv[1], "library", library_scopes, 2,
                               argv[2]);

    /* Same origin and scope as above: only the realm keeps this token from
     * replacing the library one. */
    static const char *const live_scopes[] = { "read" };
    libvlc_add_http_auth_token(inst, argv[1], "live", live_scopes, 1,
                               argv[3]);

    const struct libvlc_parser_cfg cfg = { .version = 0 };
    libvlc_parser_t *parser = libvlc_parser_new(inst, &cfg);
    libvlc_release(inst);
    if (parser == NULL)
        return EXIT_FAILURE;

    sem_t sem;
    sem_init(&sem, 0, 0);

    libvlc_media_t *media = libvlc_media_new_location(argv[4]);
    const libvlc_parser_request_t request = {
        .version = 0,
        .media = media,
    };
    libvlc_parser_task *task = libvlc_parser_task_new_parse(parser, &request,
                                                            &cbs, &sem);
    libvlc_media_release(media);

    if (task != NULL)
    {
        if (libvlc_parser_submit(parser, task) == 0)
            sem_wait(&sem);
        else
            libvlc_parser_task_release(task);
    }

    libvlc_parser_destroy(parser);
    sem_destroy(&sem);

    return EXIT_SUCCESS;
}
