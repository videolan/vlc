/*****************************************************************************
 * macosx_timer.mm
 *****************************************************************************
 * Copyright (C) 2026 the VideoLAN team
 *
 * Authors: Fletcher Holt <fletcherholt649@gmail.com>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#import <Foundation/Foundation.h>
#include <algorithm>

#include "macosx_timer.hpp"
#include "../commands/cmd_generic.hpp"


MacOSXTimer::MacOSXTimer( intf_thread_t *pIntf, CmdGeneric &rCmd ):
    OSTimer( pIntf ), m_rCommand( rCmd ), m_pTimer( nil )
{
}


MacOSXTimer::~MacOSXTimer()
{
    stop();
}


void MacOSXTimer::start( int delay, bool oneShot )
{
    stop();

    m_pTimer = [NSTimer timerWithTimeInterval:std::max( delay, 1 ) / 1000.
                                      repeats:!oneShot
                                        block:^(NSTimer *) {
        m_rCommand.execute();
    }];
    [[NSRunLoop mainRunLoop] addTimer:m_pTimer forMode:NSRunLoopCommonModes];
}


void MacOSXTimer::stop()
{
    [m_pTimer invalidate];
    m_pTimer = nil;
}
