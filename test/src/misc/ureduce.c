/*****************************************************************************
 * ureduce.c: test for vlc_ureduce()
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

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#undef NDEBUG
#include <assert.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

#include <vlc_common.h>

#include "../../libvlc/test.h"

static void check(uint64_t num, uint64_t den, uint64_t max,
                  unsigned exp_num, unsigned exp_den, bool exp_exact)
{
    unsigned out_num, out_den;
    bool exact = vlc_ureduce(&out_num, &out_den, num, den, max);

    fprintf(stderr, "%" PRIu64 "/%" PRIu64 " (max %" PRIu64 ") -> %u/%u%s\n",
           num, den, max, out_num, out_den, exact ? "" : " (inexact)");
    assert(out_num == exp_num);
    assert(out_den == exp_den);
    assert(exact == exp_exact);
}

int main(void)
{
    test_init();

    /* Exact reductions */
    check(0, 1, 0, 0, 1, true);
    check(1, 0, 0, 0, 1, true); /* no denominator: 0/1 */
    check(30000, 1001, 0, 30000, 1001, true);
    check(48000, 96000, 0, 1, 2, true);
    check(UINT64_C(441000000000), UINT64_C(10000000), 10000000,
          44100, 1, true);

    /* Approximations, with terms that do not fit */
    check(UINT64_C(3000000000000), UINT64_C(1001000000007), 65535,
          3000, 1001, false);
    check(1, UINT64_C(20000000), 10000000, 0, 1, false);

    /* Values above the maximum saturate, with a valid denominator */
    check(20000000, 1, 10000000, 10000000, 1, false);
    check(UINT64_C(20000001), 2, 10000000, 10000000, 1, false);
    check(UINT64_MAX, 1, 0, UINT_MAX, 1, false);
    /* A maximum above UINT_MAX is not one: the terms must still fit */
    check(1, UINT64_C(1) + UINT_MAX, UINT64_MAX, 0, 1, false);

    /* Numerators above INT64_MAX */
    check(UINT64_MAX - 9999999, 3, 10000000, 10000000, 1, false);
    check(UINT64_C(0x8000000000000000), UINT64_C(0x4000000000000000), 0,
          2, 1, true);
    check(UINT64_MAX, UINT64_MAX, 0, 1, 1, true);
    check(UINT64_MAX, UINT64_MAX - 1, 65535, 1, 1, false);

    return 0;
}
