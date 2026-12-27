/*****************************************************************************
 * podcast.c: test of the podcast (RSS) playlist parser
 *****************************************************************************
 * Copyright (C) 2026 VideoLAN and VLC authors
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

#include <vlc/vlc.h>
#include "../../../../lib/libvlc_internal.h"
#include "../../../libvlc/test.h"

#include <vlc_common.h>
#include <vlc_demux.h>
#include <vlc_input_item.h>
/* module_exists() */
#include <vlc_modules.h>

#define NOPURI(n) INPUT_ITEM_URI_NOP "/bar" #n

#define FEED_START \
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" \
    "<rss version=\"2.0\"><channel><title>feed</title>\n" \
    "<link>" NOPURI(9) "</link>\n"
#define FEED_END "</channel></rss>\n"

struct scenario
{
    const char *name;
    const char *feed;
    struct
    {
        const char *name;
        const char *uri;
    } items[3]; /* expected items, the last one is always empty */
};

static const struct scenario scenarios[] = {
    /* The enclosures are the media, the links are only web pages */
    {
        "enclosures",
        FEED_START
        "<item><title>page</title><link>" NOPURI(8) "</link></item>\n"
        "<item><title>page</title><link>" NOPURI(7) "</link></item>\n"
        "<item><title>first</title><link>" NOPURI(6) "</link>\n"
        "<enclosure url=\"" NOPURI(0) "\" length=\"1\" type=\"audio/ogg\"/></item>\n"
        "<item><title>page</title><link>" NOPURI(5) "</link></item>\n"
        "<item><title>second</title>\n"
        "<enclosure url=\"" NOPURI(1) "\"/></item>\n"
        FEED_END,
        { { "first", NOPURI(0) }, { "second", NOPURI(1) } },
    },
    /* Without any enclosure, the links are the media */
    {
        "links",
        FEED_START
        "<item><title>nothing</title></item>\n"
        "<item><title>first</title><link>" NOPURI(0) "</link></item>\n"
        "<item><title>nothing</title></item>\n"
        "<item><title>blank</title><link><![CDATA[ ]]></link></item>\n"
        "<item><title>second</title><link>\n"
        "  " NOPURI(1) "\n"
        "</link></item>\n"
        FEED_END,
        { { "first", NOPURI(0) }, { "second", NOPURI(1) } },
    },
    /* The end of the feed is missing */
    {
        "truncated",
        FEED_START
        "<item><title>first</title><enclosure url=\"" NOPURI(0) "\"/></item>\n"
        "<item><title>second</title><enclosure url=\"" NOPURI(1) "\"/>\n",
        { { "first", NOPURI(0) } },
    },
};

static void run(vlc_object_t *obj, const struct scenario *sc)
{
    test_log("%s\n", sc->name);

    stream_t *s = vlc_stream_MemoryNew(obj, (uint8_t *)sc->feed,
                                       strlen(sc->feed), true);
    assert(s != NULL);
    demux_t *pl = demux_New(obj, "podcast", INPUT_ITEM_URI_NOP, s, NULL);
    assert(pl != NULL && pl->pf_readdir != NULL);

    input_item_t *item = input_item_New(NULL, NULL);
    assert(item != NULL);
    input_item_node_t *node = input_item_node_Create(item);
    assert(node != NULL);

    /* The parser stores the feed properties in the item of the demuxer */
    pl->p_input_item = item;
    int ret = pl->pf_readdir(pl, node);
    assert(ret == VLC_SUCCESS);

    for (int i = 0; i < node->i_children; i++)
    {
        const input_item_t *found = node->pp_children[i]->p_item;

        test_log("  %s: %s\n", found->psz_name, found->psz_uri);
        assert(sc->items[i].name != NULL);
        assert(strcmp(found->psz_name, sc->items[i].name) == 0);
        assert(strcmp(found->psz_uri, sc->items[i].uri) == 0);
    }
    /* No item is missing */
    assert(sc->items[node->i_children].name == NULL);

    input_item_node_Delete(node);
    input_item_Release(item);
    demux_Delete(pl);
}

int main(void)
{
    test_init();

    libvlc_instance_t *vlc = libvlc_new(0, NULL);
    assert(vlc != NULL);

    if (!module_exists("xml"))
    {
        test_log("xml is required, skipping...\n");
        libvlc_release(vlc);
        return 77;
    }

    for (size_t i = 0; i < ARRAY_SIZE(scenarios); i++)
        run(VLC_OBJECT(vlc->p_libvlc_int), &scenarios[i]);

    libvlc_release(vlc);
    return 0;
}
