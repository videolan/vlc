// Copyright © 2026 VideoLabs, VLC authors and VideoLAN
// SPDX-License-Identifier: ISC
//
// Authors: Steve Lhomme <robux4@videolabs.io>

#include <vlc_common.h>

int CreateMatrixMixer( vlc_object_t * );

#define SWRESAMPLER_MODULE \
    set_description( N_("Audio filter to remap audio channels with libswresample") ) \
    set_capability( "audio converter", 4 ) \
    set_subcategory( SUBCAT_AUDIO_AFILTER ) \
    set_callback( CreateMatrixMixer )
