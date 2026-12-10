/*****************************************************************************
 * cc.c : CC 608/708 subtitles decoder
 *****************************************************************************
 * Copyright © 2007-2011 Laurent Aimar, VLC authors and VideoLAN
 *             2011-2016 VLC authors and VideoLAN
 *             2016-2017 VideoLabs, VLC authors and VideoLAN
 *
 * Authors: Laurent Aimar < fenrir # via.ecp.fr>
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

/*****************************************************************************
 * Preamble
 *****************************************************************************/
/* The EIA 608 decoder part has been initially based on ccextractor (GPL)
 * and rewritten */

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <assert.h>

#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_codec.h>
#include <vlc_charset.h>

#include "substext.h"
#include "cea708.h"

#if 0
#define Debug(code) code
#else
#define Debug(code)
#endif

/*****************************************************************************
 * Module descriptor.
 *****************************************************************************/
static int  Open ( vlc_object_t * );
static void Close( vlc_object_t * );

#define OPAQUE_TEXT N_("Opacity")
#define OPAQUE_LONGTEXT N_("Setting to true " \
        "makes the text to be boxed and maybe easier to read." )

vlc_module_begin ()
    set_shortname( N_("CC 608/708"))
    set_description( N_("Closed Captions decoder") )
    set_capability( "spu decoder", 50 )
    set_subcategory( SUBCAT_INPUT_SCODEC )
    set_callbacks( Open, Close )

    add_bool( "cc-opaque", true,
                 OPAQUE_TEXT, OPAQUE_LONGTEXT )
vlc_module_end ()

/*****************************************************************************
 * Local prototypes
 *****************************************************************************/
typedef enum
{
    EIA608_MODE_POPUP = 0,
    EIA608_MODE_ROLLUP_2 = 1,
    EIA608_MODE_ROLLUP_3 = 2,
    EIA608_MODE_ROLLUP_4 = 3,
    EIA608_MODE_PAINTON = 4,
} eia608_mode_t;

typedef enum
{
    EIA608_COLOR_WHITE = 0,
    EIA608_COLOR_GREEN = 1,
    EIA608_COLOR_BLUE = 2,
    EIA608_COLOR_CYAN = 3,
    EIA608_COLOR_RED = 4,
    EIA608_COLOR_YELLOW = 5,
    EIA608_COLOR_MAGENTA = 6,
    EIA608_COLOR_BLACK = 7, /* Foreground Black, an optional attribute code */
} eia608_color_t;

/* The background of a cell: a colour, opaque, semi-transparent or
 * transparent, from the optional attribute codes */
typedef enum
{
    EIA608_BACKGROUND_BLACK   = 0, /* the default */
    EIA608_BACKGROUND_WHITE   = 1,
    EIA608_BACKGROUND_GREEN   = 2,
    EIA608_BACKGROUND_BLUE    = 3,
    EIA608_BACKGROUND_CYAN    = 4,
    EIA608_BACKGROUND_RED     = 5,
    EIA608_BACKGROUND_YELLOW  = 6,
    EIA608_BACKGROUND_MAGENTA = 7,
    EIA608_BACKGROUND_SEMI        = 0x08, /* semi-transparent */
    EIA608_BACKGROUND_TRANSPARENT = 0x10, /* Background Transparent */
} eia608_background_t;
#define EIA608_BACKGROUND_DEFAULT EIA608_BACKGROUND_BLACK

typedef enum
{
    EIA608_FONT_REGULAR    = 0x00,
    EIA608_FONT_ITALICS    = 0x01,
    EIA608_FONT_UNDERLINE  = 0x02,
    EIA608_FONT_UNDERLINE_ITALICS = EIA608_FONT_UNDERLINE | EIA608_FONT_ITALICS,
    EIA608_FONT_FLASH      = 0x04, /* Flash On, until the next PAC or mid-row code */
} eia608_font_t;

#define EIA608_SCREEN_ROWS 15
#define EIA608_SCREEN_COLUMNS 32

#define EIA608_MARGIN  0.10f
#define EIA608_VISIBLE (1.0f - EIA608_MARGIN * 2)

/* The automatic erasure of a displayed caption. The decoder gives the
 * caption a stop this far ahead, and pushes that stop back while data keeps
 * arriving, by queueing the screen again once the stop is nearer than the
 * renewal margin. The caption therefore lives from the margin to the whole
 * span after the last pair of its channel, and the screen is queued again
 * at most once per the difference of the two. CTA-608-E Annex C.9 asks for
 * no less than sixteen seconds, longer than the most enduring caption of a
 * service. */
#define EIA608_EXPIRY        VLC_TICK_FROM_SEC(24)
#define EIA608_EXPIRY_RENEW  VLC_TICK_FROM_SEC(16)
#define FONT_TO_LINE_HEIGHT_RATIO 1.06

struct eia608_screen // A CC buffer
{
    uint8_t characters[EIA608_SCREEN_ROWS][EIA608_SCREEN_COLUMNS+1]; // 0: a cell nothing has addressed
    eia608_color_t colors[EIA608_SCREEN_ROWS][EIA608_SCREEN_COLUMNS+1];
    eia608_font_t fonts[EIA608_SCREEN_ROWS][EIA608_SCREEN_COLUMNS+1]; // Extra char at the end for a 0
    uint8_t backgrounds[EIA608_SCREEN_ROWS][EIA608_SCREEN_COLUMNS+1]; // eia608_background_t
    int row_used[EIA608_SCREEN_ROWS]; // Any data in row?
};
typedef struct eia608_screen eia608_screen;

typedef enum
{
    EIA608_STATUS_DEFAULT         = 0x00,
    EIA608_STATUS_CHANGED         = 0x01, /* current screen has been altered */
    EIA608_STATUS_CAPTION_ENDED   = 0x02, /* screen flip */
    EIA608_STATUS_CAPTION_CLEARED = 0x04, /* active screen erased */
    EIA608_STATUS_DATA            = 0x08, /* the pair carried data of the channel */
    EIA608_STATUS_DISPLAY         = EIA608_STATUS_CAPTION_CLEARED | EIA608_STATUS_CAPTION_ENDED,
} eia608_status_t;

/* The first byte of a pair tells what it carries: a code of the XDS data
 * channel, a control code, or a displayable character (CTA-608-E 6.1) */
#define EIA608_CHAR_FIRST 0x20

/* The decoder keeps the special and the extended characters in the room
 * above the standard set, so that one byte names any character a service
 * can send. The transparent space is the tenth special character. */
#define EIA608_CHAR_SPECIAL     0x80 /* 11h 30h to 3Fh, sixteen of them */
#define EIA608_CHAR_TRANSPARENT 0x89
#define EIA608_CHAR_EXTENDED_1  0x90 /* 12h 20h to 3Fh, thirty-two */
#define EIA608_CHAR_EXTENDED_2  0xb0 /* 13h 20h to 3Fh, thirty-two */

/* Bit 7 of a byte carries the odd parity, the rest the data */
#define EIA608_DATA_BITS 0x7f

/* An XDS packet opens with a class code and closes with End All. XDS
 * travels in field 2 only (CTA-608-E 8.6) */
enum eia608_xds_code
{
    EIA608_XDS_CLASS_FIRST = 0x01,
    EIA608_XDS_CLASS_LAST  = 0x0e,
    EIA608_XDS_END         = 0x0f, /* End All */
};

/* The first byte of a control code pair, for the first data channel; the
 * second channel sets EIA608_CTRL_CHANNEL2 on it. The specification gives
 * these no abbreviation, so each is named after what its second byte
 * carries. 16h carries nothing. */
enum eia608_control_byte
{
    EIA608_CTRL_FIRST      = 0x10,
    EIA608_CTRL_BACKGROUND = 0x10, /* background attributes, and row 11 PACs */
    EIA608_CTRL_MIDROW     = 0x11, /* mid-row codes and the special characters */
    EIA608_CTRL_EXTENDED_1 = 0x12, /* the extended set of Tables 5 to 7 */
    EIA608_CTRL_EXTENDED_2 = 0x13, /* the extended set of Tables 8 to 10 */
    EIA608_CTRL_MISC       = 0x14, /* the miscellaneous control codes */
    EIA608_CTRL_MISC_ALT   = 0x15, /* the same, under the other first byte */
    EIA608_CTRL_TAB        = 0x17, /* the tab offsets and the attribute codes */
    EIA608_CTRL_LAST       = 0x17,
    EIA608_CTRL_CHANNEL2   = 0x08, /* the bit that names the second channel */
};

/* The miscellaneous control codes, the second byte of a 14h or 15h pair
 * (CTA-608-E 6.4) */
enum eia608_misc_code
{
    EIA608_MISC_RCL = 0x20, /* Resume caption loading */
    EIA608_MISC_BS,         /* Backspace */
    EIA608_MISC_AOF,        /* Reserved, once Alarm Off */
    EIA608_MISC_AON,        /* Reserved, once Alarm On */
    EIA608_MISC_DER,        /* Delete to end of row */
    EIA608_MISC_RU2,        /* Roll-up captions, two rows */
    EIA608_MISC_RU3,        /* Roll-up captions, three rows */
    EIA608_MISC_RU4,        /* Roll-up captions, four rows */
    EIA608_MISC_FON,        /* Flash on */
    EIA608_MISC_RDC,        /* Resume direct captioning */
    EIA608_MISC_TR,         /* Text restart */
    EIA608_MISC_RTD,        /* Resume text display */
    EIA608_MISC_EDM,        /* Erase displayed memory */
    EIA608_MISC_CR,         /* Carriage return */
    EIA608_MISC_ENM,        /* Erase non-displayed memory */
    EIA608_MISC_EOC,        /* End of caption */
};

/* The tab offsets, the second byte of a 17h pair (CTA-608-E 6.3) */
enum eia608_tab_code
{
    EIA608_TAB_TO1 = 0x21,  /* Move the cursor on by one column */
    EIA608_TAB_TO2,         /* by two */
    EIA608_TAB_TO3,         /* by three */
};

/* The attribute codes that follow the tab offsets in a 17h pair, which the
 * spec names after what they do to the foreground (CTA-608-E 6.2) */
enum eia608_attribute_code
{
    EIA608_ATTR_BT = 0x2d,  /* Background transparent */
    EIA608_ATTR_FA,         /* Foreground black */
    EIA608_ATTR_FAU,        /* Foreground black, underline */
};

static const struct {
    eia608_color_t  i_color;
    eia608_font_t   i_font;
    int             i_column;
} pac2_attribs[]= {
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_GREEN,   EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_GREEN,   EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_BLUE,    EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_BLUE,    EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_CYAN,    EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_CYAN,    EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_RED,     EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_RED,     EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_YELLOW,  EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_YELLOW,  EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_MAGENTA, EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_MAGENTA, EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_ITALICS,           0 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE_ITALICS, 0 },

    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,           0 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,         0 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,           4 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,         4 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,           8 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,         8 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,          12 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,        12 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,          16 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,        16 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,          20 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,        20 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,          24 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,        24 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_REGULAR,          28 },
    { EIA608_COLOR_WHITE,   EIA608_FONT_UNDERLINE,        28 } ,
};

#define EIA608_COLOR_DEFAULT EIA608_COLOR_WHITE

static const uint32_t rgi_eia608_colors[] = {
    0xffffff,  // white
    0x00ff00,  // green
    0x0000ff,  // blue
    0x00ffff,  // cyan
    0xff0000,  // red
    0xffff00,  // yellow
    0xff00ff,  // magenta
    0x000000,  // black
};

static const uint32_t rgi_eia608_backgrounds[] = {
    0x000000,  // black
    0xffffff,  // white
    0x00ff00,  // green
    0x0000ff,  // blue
    0x00ffff,  // cyan
    0xff0000,  // red
    0xffff00,  // yellow
    0xff00ff,  // magenta
};

typedef struct
{
    /* Current channel (used to reject packet without channel information) */
    int i_channel;

    /* The field the data channel travels in: 0 for field 1, which doubles
     * its control codes, 1 for field 2, which does not */
    int i_field;

    /* */
    int           i_screen; /* Displayed screen */
    eia608_screen screen[2];

    struct
    {
        int i_row;
        int i_column;
    } cursor;

    /* */
    eia608_mode_t mode;
    bool b_text; /* Text mode: the data channel carries text, not captions */
    eia608_color_t color;
    eia608_font_t font;
    uint8_t background; /* eia608_background_t */

    /* The control code acted upon in the previous pair: its copy in this
     * one is redundant */
    struct
    {
        uint8_t d1;
        uint8_t d2;
    } last;
} eia608_t;

static void         Eia608Init( eia608_t *, int i_field );
static eia608_status_t Eia608Parse( eia608_t *h, int i_channel_selected, const uint8_t data[2] );
static void         Eia608FillUpdaterRegions( subtext_updater_sys_t *p_updater, eia608_t *h );
static bool         Eia608IsDisplayed( const eia608_t *h );
static void         Eia608Expire( eia608_t *h );

/* It will be enough up to 63 B frames, which is far too high for
 * broadcast environment */
#define CC_MAX_REORDER_SIZE (64)
typedef struct
{
    int      i_queue;
    block_t *p_queue;

    int i_field;
    int i_channel;

    int i_reorder_depth;

    cea708_demux_t *p_dtvcc;

    cea708_t *p_cea708;
    eia608_t *p_eia608;
    bool b_opaque;

    /* The stop of the subpicture queued last, which the automatic erasure
     * of the displayed caption is due at */
    vlc_tick_t i_expiry;
} decoder_sys_t;

static int Decode( decoder_t *, block_t * );
static void Flush( decoder_t * );

static void DTVCC_ServiceData_Handler( void *priv, uint8_t i_sid, vlc_tick_t i_time,
                                       const uint8_t *p_data, size_t i_data )
{
    decoder_t *p_dec = priv;
    decoder_sys_t *p_sys = p_dec->p_sys;
    //msg_Err( p_dec, "DTVCC_ServiceData_Handler sid %d bytes %ld", i_sid, i_data );
    if( i_sid == 1 + p_dec->fmt_in->subs.cc.i_channel )
        CEA708_Decoder_Push( p_sys->p_cea708, i_time, p_data, i_data );
}

/*****************************************************************************
 * Open: probe the decoder and return score
 *****************************************************************************
 * Tries to launch a decoder and return score so that the interface is able
 * to chose.
 *****************************************************************************/
static int Open( vlc_object_t *p_this )
{
    decoder_t     *p_dec = (decoder_t*)p_this;
    decoder_sys_t *p_sys;

    if( ( p_dec->fmt_in->i_codec != VLC_CODEC_CEA608 ||
          p_dec->fmt_in->subs.cc.i_channel > 3 ) &&
        ( p_dec->fmt_in->i_codec != VLC_CODEC_CEA708 ||
          p_dec->fmt_in->subs.cc.i_channel > 63 ) )
        return VLC_EGENERIC;

    p_dec->pf_decode = Decode;
    p_dec->pf_flush  = Flush;

    /* Allocate the memory needed to store the decoder's structure */
    p_dec->p_sys = p_sys = calloc( 1, sizeof( *p_sys ) );
    if( p_sys == NULL )
        return VLC_ENOMEM;

    if( p_dec->fmt_in->i_codec == VLC_CODEC_CEA608 )
    {
        /*  0 -> i_field = 0; i_channel = 1;
            1 -> i_field = 0; i_channel = 2;
            2 -> i_field = 1; i_channel = 1;
            3 -> i_field = 1; i_channel = 2; */
        p_sys->i_field = p_dec->fmt_in->subs.cc.i_channel >> 1;
        p_sys->i_channel = 1 + (p_dec->fmt_in->subs.cc.i_channel & 1);

        p_sys->p_eia608 = malloc(sizeof(*p_sys->p_eia608));
        if( !p_sys->p_eia608 )
        {
            free( p_sys );
            return VLC_ENOMEM;
        }
        Eia608Init( p_sys->p_eia608, p_sys->i_field );
    }
    else
    {
        p_sys->p_dtvcc = CEA708_DTVCC_Demuxer_New( p_dec, DTVCC_ServiceData_Handler );
        if( !p_sys->p_dtvcc )
        {
            free( p_sys );
            return VLC_ENOMEM;
        }

        p_sys->p_cea708 = CEA708_Decoder_New( p_dec );
        if( !p_sys->p_cea708 )
        {
            CEA708_DTVCC_Demuxer_Release( p_sys->p_dtvcc );
            free( p_sys );
            return VLC_ENOMEM;
        }

         p_sys->i_channel = p_dec->fmt_in->subs.cc.i_channel;
    }

    p_sys->b_opaque = var_InheritBool( p_dec, "cc-opaque" );
    p_sys->i_expiry = VLC_TICK_INVALID;
    p_sys->i_reorder_depth = p_dec->fmt_in->subs.cc.i_reorder_depth;

    p_dec->fmt_out.i_codec = VLC_CODEC_TEXT;

    return VLC_SUCCESS;
}

/*****************************************************************************
 * Flush:
 *****************************************************************************/
static void Flush( decoder_t *p_dec )
{
    decoder_sys_t *p_sys = p_dec->p_sys;

    if( p_sys->p_eia608 )
    {
        Eia608Init( p_sys->p_eia608, p_sys->i_field );
    }
    else
    {
        CEA708_DTVCC_Demuxer_Flush( p_sys->p_dtvcc );
        CEA708_Decoder_Flush( p_sys->p_cea708 );
    }

    block_ChainRelease( p_sys->p_queue );
    p_sys->p_queue = NULL;
    p_sys->i_queue = 0;
    p_sys->i_expiry = VLC_TICK_INVALID;
}

/****************************************************************************
 * Decode: the whole thing
 ****************************************************************************
 *
 ****************************************************************************/
static void     Push( decoder_t *, block_t * );
static block_t *Pop( decoder_t *, bool );
static void     Convert( decoder_t *, vlc_tick_t, const uint8_t *, size_t );

static bool DoDecode( decoder_t *p_dec, bool b_drain )
{
    block_t *p_block = Pop( p_dec, b_drain );
    if( !p_block )
        return false;

    Convert( p_dec, p_block->i_pts, p_block->p_buffer, p_block->i_buffer );
    block_Release( p_block );

    return true;
}

static int Decode( decoder_t *p_dec, block_t *p_block )
{
    decoder_sys_t *p_sys = p_dec->p_sys;

    if( p_block )
    {
        /* Reset decoder if needed */
        if( p_block->i_flags & (BLOCK_FLAG_DISCONTINUITY | BLOCK_FLAG_CORRUPTED) )
        {
            /* Drain */
            for( ; DoDecode( p_dec, true ) ; );
            if( p_sys->p_eia608 )
            {
                Eia608Init( p_sys->p_eia608, p_sys->i_field );
                p_sys->i_expiry = VLC_TICK_INVALID;
            }
            else
            {
                CEA708_DTVCC_Demuxer_Flush( p_sys->p_dtvcc );
                CEA708_Decoder_Flush( p_sys->p_cea708 );
            }

            if( (p_block->i_flags & BLOCK_FLAG_CORRUPTED) || p_block->i_buffer < 1 )
            {
                block_Release( p_block );
                return VLCDEC_SUCCESS;
            }
        }

        /* XXX Cc captions data are OUT OF ORDER (because we receive them in the bitstream
         * order (ie ordered by video picture dts) instead of the display order.
         *  We will simulate a simple IPB buffer scheme
         * and reorder with pts.
         * XXX it won't work with H264 which use non out of order B picture or MMCO */
        if( p_sys->i_reorder_depth == 0 )
        {
            /* Wait for a P and output all *previous* picture by pts order (for
             * hierarchical B frames) */
            if( (p_block->i_flags & BLOCK_FLAG_TYPE_B) == 0 )
                for( ; DoDecode( p_dec, true ); );
        }

        Push( p_dec, p_block );
    }

    const bool b_no_reorder = (p_dec->fmt_in->subs.cc.i_reorder_depth < 0);
    for( ; DoDecode( p_dec, (p_block == NULL) || b_no_reorder ); );

    return VLCDEC_SUCCESS;
}

/*****************************************************************************
 * CloseDecoder: clean up the decoder
 *****************************************************************************/
static void Close( vlc_object_t *p_this )
{
    decoder_t *p_dec = (decoder_t *)p_this;
    decoder_sys_t *p_sys = p_dec->p_sys;

    free( p_sys->p_eia608 );
    if( p_sys->p_cea708 )
    {
        CEA708_Decoder_Release( p_sys->p_cea708 );
        CEA708_DTVCC_Demuxer_Release( p_sys->p_dtvcc );
    }

    block_ChainRelease( p_sys->p_queue );
    free( p_sys );
}

/*****************************************************************************
 *
 *****************************************************************************/
static void Push( decoder_t *p_dec, block_t *p_block )
{
    decoder_sys_t *p_sys = p_dec->p_sys;

    if( p_sys->i_queue >= CC_MAX_REORDER_SIZE )
    {
        block_Release( Pop( p_dec, true ) );
        msg_Warn( p_dec, "Trashing a CC entry" );
    }

    block_t **pp_block;
    /* find insertion point */
    for( pp_block = &p_sys->p_queue; *pp_block ; pp_block = &((*pp_block)->p_next) )
    {
        if( p_block->i_pts == VLC_TICK_INVALID || (*pp_block)->i_pts == VLC_TICK_INVALID )
            continue;
        if( p_block->i_pts < (*pp_block)->i_pts )
        {
            if( p_sys->i_reorder_depth > 0 &&
                p_sys->i_queue < p_sys->i_reorder_depth &&
                pp_block == &p_sys->p_queue )
            {
                msg_Info( p_dec, "Increasing reorder depth to %d", ++p_sys->i_reorder_depth );
            }
            break;
        }
    }
    /* Insert, keeping a pts and/or fifo ordered list */
    p_block->p_next = *pp_block ? *pp_block : NULL;
    *pp_block = p_block;
    p_sys->i_queue++;
}

static block_t *Pop( decoder_t *p_dec, bool b_forced )
{
    decoder_sys_t *p_sys = p_dec->p_sys;
    block_t *p_block;

     if( p_sys->i_queue == 0 )
         return NULL;

     if( !b_forced && p_sys->i_queue < CC_MAX_REORDER_SIZE )
     {
        if( p_sys->i_queue < p_sys->i_reorder_depth || p_sys->i_reorder_depth == 0 )
            return NULL;
     }

     /* dequeue head */
     p_block = p_sys->p_queue;
     p_sys->p_queue = p_block->p_next;
     p_block->p_next = NULL;
     p_sys->i_queue--;

    return p_block;
}

static subpicture_t *Subtitle( decoder_t *p_dec, eia608_t *h, vlc_tick_t i_pts )
{
    //decoder_sys_t *p_sys = p_dec->p_sys;
    subpicture_t *p_spu = NULL;

    /* We cannot display a subpicture with no date */
    if( i_pts == VLC_TICK_INVALID )
        return NULL;

    /* Create the subpicture unit */
    p_spu = decoder_NewSubpictureText( p_dec );
    if( !p_spu )
        return NULL;

    p_spu->i_start    = i_pts;
    /* A caption stays until the stream erases or replaces it, or until the
     * automatic erasure that the loss of data calls for: the next
     * subpicture ends this one, and the decoder pushes that stop back
     * while the stream keeps carrying data */
    p_spu->i_stop     = i_pts + EIA608_EXPIRY;
    p_spu->b_ephemer  = true;

    subtext_updater_sys_t *p_spu_sys = p_spu->updater.sys;
    decoder_sys_t *p_dec_sys = p_dec->p_sys;

    /* Set first region defaults */
    /* The "leavetext" alignment is a special mode where the subpicture
       region itself gets aligned, but the text inside it does not */
    p_spu_sys->region.b_absolute = false; p_spu_sys->region.b_in_window = false;
    p_spu_sys->region.align = SUBPICTURE_ALIGN_TOP|SUBPICTURE_ALIGN_LEFT;
    p_spu_sys->region.inner_align = SUBPICTURE_ALIGN_BOTTOM|SUBPICTURE_ALIGN_LEFT;
    p_spu_sys->region.flags = UPDT_REGION_IGNORE_BACKGROUND | UPDT_REGION_USES_GRID_COORDINATES;

    /* Set style defaults (will be added to segments if none set) */
    p_spu_sys->p_default_style->i_style_flags |= STYLE_MONOSPACED;
    if( p_dec_sys->b_opaque )
    {
        p_spu_sys->p_default_style->i_background_alpha = STYLE_ALPHA_OPAQUE;
        p_spu_sys->p_default_style->i_features |= STYLE_HAS_BACKGROUND_ALPHA;
        p_spu_sys->p_default_style->i_style_flags |= STYLE_BACKGROUND;
    }
    p_spu_sys->margin_ratio = EIA608_MARGIN;
    p_spu_sys->p_default_style->i_font_color = rgi_eia608_colors[EIA608_COLOR_DEFAULT];
    /* FCC defined "safe area" for EIA-608 captions is 80% of the height of the display */
    p_spu_sys->p_default_style->f_font_relsize = EIA608_VISIBLE * 100 / EIA608_SCREEN_ROWS /
                                                 FONT_TO_LINE_HEIGHT_RATIO;
    p_spu_sys->p_default_style->i_features |= (STYLE_HAS_FONT_COLOR | STYLE_HAS_FLAGS);

    Eia608FillUpdaterRegions( p_spu_sys, h );

    return p_spu;
}

static void Convert( decoder_t *p_dec, vlc_tick_t i_pts,
                     const uint8_t *p_buffer, size_t i_buffer )
{
    decoder_sys_t *p_sys = p_dec->p_sys;

    unsigned i_ticks = 0;
    while( i_buffer >= 3 )
    {
        if( (p_buffer[0] & 0x04) /* Valid bit */ )
        {
            const vlc_tick_t i_spupts = i_pts + vlc_tick_from_samples(i_ticks, 1200/3);
            /* Mask off the specific i_field bit, else some sequences can be lost. */
            if ( p_sys->p_eia608 &&
                (p_buffer[0] & 0x03) == p_sys->i_field )
            {
                /* The caption left the screen at its stop: erase it before
                 * the pair is parsed, so that a later pair of its channel
                 * does not show it again. An End of Caption arriving now
                 * still shows the caption it ends */
                if( p_sys->i_expiry != VLC_TICK_INVALID &&
                    i_spupts >= p_sys->i_expiry )
                {
                    Eia608Expire( p_sys->p_eia608 );
                    p_sys->i_expiry = VLC_TICK_INVALID;
                }

                eia608_status_t i_status = Eia608Parse( p_sys->p_eia608,
                                                        p_sys->i_channel, &p_buffer[1] );

                /* a caption is ready or removed, process its screen */
                /*
                 * In case of rollup/painton with 1 packet/frame, we need
                 * to update on Changed status.
                 * Batch decoding might be incorrect if those in
                 * large number of commands (mp4, ...) then.
                 * see CEAv1.2zero.trp tests */
                /* and the screen is queued again as its stop comes close,
                 * while the stream carries data for the channel, so that
                 * the automatic erasure only follows the loss of data */
                if( (i_status & (EIA608_STATUS_DISPLAY | EIA608_STATUS_CHANGED)) ||
                    ( (i_status & EIA608_STATUS_DATA) &&
                      p_sys->i_expiry != VLC_TICK_INVALID &&
                      i_spupts + EIA608_EXPIRY_RENEW >= p_sys->i_expiry &&
                      Eia608IsDisplayed( p_sys->p_eia608 ) ) )
                {
                    Debug(printf("\n"));
                    subpicture_t *p_spu = Subtitle( p_dec, p_sys->p_eia608, i_spupts );
                    if( p_spu )
                    {
                        p_sys->i_expiry = p_spu->i_stop;
                        decoder_QueueSub( p_dec, p_spu );
                    }
                }
            }
            else if( p_sys->p_cea708 && (p_buffer[0] & 0x03) >= 2 )
            {
                CEA708_DTVCC_Demuxer_Push( p_sys->p_dtvcc, i_spupts, p_buffer );
            }
        }

        i_ticks++;

        i_buffer -= 3;
        p_buffer += 3;
    }
}


/*****************************************************************************
 *
 *****************************************************************************/
static void Eia608Cursor( eia608_t *h, int dx )
{
    h->cursor.i_column += dx;
    if( h->cursor.i_column < 0 )
        h->cursor.i_column = 0;
    else if( h->cursor.i_column > EIA608_SCREEN_COLUMNS-1 )
        h->cursor.i_column = EIA608_SCREEN_COLUMNS-1;
}
static void Eia608ClearScreenRowX( eia608_t *h, int i_screen, int i_row, int x )
{
    eia608_screen *screen = &h->screen[i_screen];

    if( x == 0 )
    {
        screen->row_used[i_row] = false;
    }
    else
    {
        screen->row_used[i_row] = false;
        for( int i = 0; i < x; i++ )
        {
            if( screen->characters[i_row][i] != 0 ||
                screen->colors[i_row][i] != EIA608_COLOR_DEFAULT ||
                screen->fonts[i_row][i] != EIA608_FONT_REGULAR ||
                screen->backgrounds[i_row][i] != EIA608_BACKGROUND_DEFAULT )
            {
                screen->row_used[i_row] = true;
                break;
            }
        }
    }

    for( ; x < EIA608_SCREEN_COLUMNS+1; x++ )
    {
        screen->characters[i_row][x] = 0;
        screen->colors[i_row][x] = EIA608_COLOR_DEFAULT;
        screen->fonts[i_row][x] = EIA608_FONT_REGULAR;
        screen->backgrounds[i_row][x] = EIA608_BACKGROUND_DEFAULT;
    }
}

static void Eia608ClearScreenRow( eia608_t *h, int i_screen, int i_row )
{
    Eia608ClearScreenRowX( h, i_screen, i_row, 0 );
}

static void Eia608ClearScreen( eia608_t *h, int i_screen )
{
    for( int i = 0; i < EIA608_SCREEN_ROWS; i++ )
        Eia608ClearScreenRow( h, i_screen, i );
}

static int Eia608GetWritingScreenIndex( eia608_t *h )
{
    switch( h->mode )
    {
    case EIA608_MODE_POPUP:    // Non displayed screen
        return 1 - h->i_screen;

    case EIA608_MODE_ROLLUP_2: // Displayed screen
    case EIA608_MODE_ROLLUP_3:
    case EIA608_MODE_ROLLUP_4:
    case EIA608_MODE_PAINTON:
        return h->i_screen;
    default:
        /* It cannot happen, else it is a bug */
        vlc_assert_unreachable();
        return 0;
    }
}

static void Eia608EraseScreen( eia608_t *h, bool b_displayed )
{
    Eia608ClearScreen( h, b_displayed ? h->i_screen : (1-h->i_screen) );
}

static void Eia608Write( eia608_t *h, const uint8_t c )
{
    const int i_row = h->cursor.i_row;
    const int i_column = h->cursor.i_column;
    eia608_screen *screen;

    screen = &h->screen[Eia608GetWritingScreenIndex( h )];

    screen->characters[i_row][i_column] = c;
    screen->colors[i_row][i_column] = h->color;
    screen->fonts[i_row][i_column] = h->font;
    screen->backgrounds[i_row][i_column] = h->background;
    screen->row_used[i_row] = true;
    Eia608Cursor( h, 1 );
}

/* The optional attribute codes are non-spacing and carry an automatic
 * backspace: the decoder steps over the standard space that the service
 * is expected to send before the code, and writes a space of its own,
 * which takes the new attributes. The row then holds a single space in
 * either case, and the code shows like the cell of a mid-row code. */
static void Eia608AttributeSpace( eia608_t *h )
{
    if( h->cursor.i_column > 0 )
        Eia608Cursor( h, -1 );
    Eia608Write( h, ' ' );
}
static void Eia608Erase( eia608_t *h )
{
    const int i_row = h->cursor.i_row;
    const int i_column = h->cursor.i_column - 1;
    eia608_screen *screen;

    if( i_column < 0 )
        return;

    screen = &h->screen[Eia608GetWritingScreenIndex( h )];

    /* The cell is empty again */
    screen->characters[i_row][i_column] = 0;
    screen->colors[i_row][i_column] = EIA608_COLOR_DEFAULT;
    screen->fonts[i_row][i_column] = EIA608_FONT_REGULAR;
    screen->backgrounds[i_row][i_column] = EIA608_BACKGROUND_DEFAULT;
    Eia608Cursor( h, -1 );
}
static void Eia608EraseToEndOfRow( eia608_t *h )
{
    Eia608ClearScreenRowX( h, Eia608GetWritingScreenIndex( h ), h->cursor.i_row, h->cursor.i_column );
}

/* The height of the roll-up window, 0 outside roll-up style */
static int Eia608RollUpRows( const eia608_t *h )
{
    switch( h->mode )
    {
    case EIA608_MODE_ROLLUP_2: return 2;
    case EIA608_MODE_ROLLUP_3: return 3;
    case EIA608_MODE_ROLLUP_4: return 4;
    default:                   return 0;
    }
}

/* Erase the rows above the roll-up window: a smaller window turns its top
 * rows off at once. Returns whether anything was displayed there. */
static bool Eia608TrimRollUpWindow( eia608_t *h )
{
    const int i_rows = Eia608RollUpRows( h );
    bool b_changed = false;

    if( i_rows == 0 )
        return false;

    const int i_screen = Eia608GetWritingScreenIndex( h );
    for( int i = 0; i <= h->cursor.i_row - i_rows; i++ )
    {
        if( h->screen[i_screen].row_used[i] )
            b_changed = true;
        Eia608ClearScreenRow( h, i_screen, i );
    }
    return b_changed;
}

/* A preamble address code naming another base row moves the whole roll-up
 * window there, intact and without erasing */
static void Eia608MoveRollUpWindow( eia608_t *h, int i_row )
{
    const int i_rows = Eia608RollUpRows( h );
    const int i_screen = Eia608GetWritingScreenIndex( h );
    eia608_screen *screen = &h->screen[i_screen];
    const eia608_screen old = *screen;

    for( int i = 0; i < i_rows; i++ )
    {
        const int i_from = h->cursor.i_row - i;
        if( i_from >= 0 )
            Eia608ClearScreenRow( h, i_screen, i_from );
    }
    for( int i = 0; i < i_rows; i++ )
    {
        const int i_from = h->cursor.i_row - i;
        const int i_to = i_row - i;
        if( i_from < 0 || i_to < 0 )
            continue;
        memcpy( screen->characters[i_to], old.characters[i_from], sizeof(screen->characters[0]) );
        memcpy( screen->colors[i_to], old.colors[i_from], sizeof(screen->colors[0]) );
        memcpy( screen->fonts[i_to], old.fonts[i_from], sizeof(screen->fonts[0]) );
        memcpy( screen->backgrounds[i_to], old.backgrounds[i_from], sizeof(screen->backgrounds[0]) );
        screen->row_used[i_to] = old.row_used[i_from];
    }
    h->cursor.i_row = i_row;
}

static void Eia608RollUp( eia608_t *h )
{
    const int i_screen = Eia608GetWritingScreenIndex( h );
    eia608_screen *screen = &h->screen[i_screen];

    /* Window size */
    const int keep_lines = Eia608RollUpRows( h );
    if( keep_lines == 0 )
        return;

    /* Reset the cursor */
    h->cursor.i_column = 0;

    /* The row the carriage return creates carries no attribute of the row
     * that rolled up: a preamble address code sets them, or they are the
     * default ones */
    h->color = EIA608_COLOR_DEFAULT;
    h->font = EIA608_FONT_REGULAR;
    h->background = EIA608_BACKGROUND_DEFAULT;

    /* Erase lines above our window */
    for( int i = 0; i < h->cursor.i_row - keep_lines; i++ )
        Eia608ClearScreenRow( h, i_screen, i );

    /* Move up */
    for( int i = 0; i < keep_lines-1; i++ )
    {
        const int i_row = h->cursor.i_row - keep_lines + i + 1;
        if( i_row < 0 )
            continue;
        assert( i_row+1 < EIA608_SCREEN_ROWS );
        memcpy( screen->characters[i_row], screen->characters[i_row+1], sizeof(*screen->characters) );
        memcpy( screen->colors[i_row], screen->colors[i_row+1], sizeof(*screen->colors) );
        memcpy( screen->fonts[i_row], screen->fonts[i_row+1], sizeof(*screen->fonts) );
        memcpy( screen->backgrounds[i_row], screen->backgrounds[i_row+1], sizeof(*screen->backgrounds) );
        screen->row_used[i_row] = screen->row_used[i_row+1];
    }
    /* Reset current row */
    Eia608ClearScreenRow( h, i_screen, h->cursor.i_row );
}
/* Check the odd parity of the pair and follow the data channel of the
 * control codes. A pair with a parity error is dropped: the pairs that
 * follow a lost character still belong to the current channel, while a
 * lost control or XDS code leaves the channel unknown. b_copy_expected
 * says that the pair before this one was a control code that was acted
 * on, so this one stands where its copy belongs. */
static bool Eia608ParseChannel( eia608_t *h, const uint8_t d[2],
                                bool b_copy_expected )
{
    static const int p4[16] = {
        0, 1, 1, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0, 1, 1, 0
    };
    if( p4[d[0] & 0xf] == p4[d[0] >> 4] ||
        p4[d[1] & 0xf] == p4[ d[1] >> 4] )
    {
        /* The pair is dropped and the row goes on. 47 CFR 15.119 (j)(1)
         * would rather a solid block (7Fh) took the place of a lost
         * character, which asks for the parity of each byte on its own.
         *
         * A control code of the XDS data channel is sent once (CTA-608-E
         * 8.6.2), so a lost one is not followed by a copy that would name
         * the channel again: the characters of its packet must not be
         * written into the caption. Field 1 carries no XDS and doubles its
         * control codes (CTA-608-E D.2), so a pair lost where the copy of
         * a code belongs is that copy and the channel stands. Field 2
         * sends its codes once, and a lost XDS Start can directly follow
         * one of them. */
        if( (d[0] & EIA608_DATA_BITS) < EIA608_CHAR_FIRST &&
            !( h->i_field == 0 && b_copy_expected ) )
            h->i_channel = -1;
        return false;
    }

    /* */
    const int d1 = d[0] & EIA608_DATA_BITS;
    if( d1 >= EIA608_CTRL_FIRST &&
        d1 <= (EIA608_CTRL_LAST | EIA608_CTRL_CHANNEL2) )
        h->i_channel = 1 + ((d1 & EIA608_CTRL_CHANNEL2) != 0);
    else if( d1 < EIA608_CTRL_FIRST )
        h->i_channel = 3; /* the XDS data channel */
    return true;
}
static eia608_status_t Eia608ParseTextAttribute( eia608_t *h, uint8_t d2 )
{
    const int i_index = d2 - 0x20;
    assert( d2 >= 0x20 && d2 <= 0x2f );

    Debug(printf("[TA %d]", i_index));
    /* The italics code keeps the colour; a colour code turns italics off */
    if( pac2_attribs[i_index].i_font & EIA608_FONT_ITALICS )
        h->font = pac2_attribs[i_index].i_font;
    else
    {
        h->color = pac2_attribs[i_index].i_color;
        h->font  = pac2_attribs[i_index].i_font;
    }
    /* A mid-row code occupies a cell, shown as a space with the new
     * attributes */
    Eia608Write( h, ' ' );

    return EIA608_STATUS_CHANGED;
}
/* 10h 20h to 2Fh: the background colour, opaque or semi-transparent */
static eia608_status_t Eia608ParseBackground( eia608_t *h, uint8_t d2 )
{
    static const uint8_t pi_background[8] = {
        EIA608_BACKGROUND_WHITE, EIA608_BACKGROUND_GREEN,
        EIA608_BACKGROUND_BLUE,  EIA608_BACKGROUND_CYAN,
        EIA608_BACKGROUND_RED,   EIA608_BACKGROUND_YELLOW,
        EIA608_BACKGROUND_MAGENTA, EIA608_BACKGROUND_BLACK,
    };
    assert( d2 >= 0x20 && d2 <= 0x2f );

    Debug(printf("[BG %d]", d2 - 0x20));
    h->background = pi_background[(d2 - 0x20) >> 1] |
                    ((d2 & 1) ? EIA608_BACKGROUND_SEMI : 0);
    Eia608AttributeSpace( h );
    return EIA608_STATUS_CHANGED;
}

/* 17h 2Dh Background Transparent, 2Eh Foreground Black, 2Fh Foreground
 * Black Underline */
static eia608_status_t Eia608ParseForeground( eia608_t *h, uint8_t d2 )
{
    assert( d2 >= EIA608_ATTR_BT && d2 <= EIA608_ATTR_FAU );

    Debug(printf("[%s]", d2 == EIA608_ATTR_BT ? "BT" :
                         d2 == EIA608_ATTR_FA ? "FA" : "FAU"));
    if( d2 == EIA608_ATTR_BT )
        h->background |= EIA608_BACKGROUND_TRANSPARENT;
    else
    {
        /* A foreground attribute code turns italics and flash off, like a
         * mid-row code, and its least significant bit sets the underline */
        h->color = EIA608_COLOR_BLACK;
        h->font = ( d2 == EIA608_ATTR_FAU ) ? EIA608_FONT_UNDERLINE
                                            : EIA608_FONT_REGULAR;
    }
    Eia608AttributeSpace( h );
    return EIA608_STATUS_CHANGED;
}

static eia608_status_t Eia608ParseSingle( eia608_t *h, const uint8_t dx )
{
    assert( dx >= 0x20 );
    Eia608Write( h, dx );
    return EIA608_STATUS_CHANGED;
}
static eia608_status_t Eia608ParseDouble( eia608_t *h, uint8_t d2 )
{
    assert( d2 >= 0x30 && d2 <= 0x3f );
    Debug(printf("\033[0;33m%s\033[0m", d2 - 0x30 + EIA608_CHAR_SPECIAL));
    Eia608Write( h, d2 - 0x30 + EIA608_CHAR_SPECIAL );
    return EIA608_STATUS_CHANGED;
}
static eia608_status_t Eia608ParseExtended( eia608_t *h, uint8_t d1, uint8_t d2 )
{
    assert( d2 >= 0x20 && d2 <= 0x3f );
    assert( d1 == EIA608_CTRL_EXTENDED_1 || d1 == EIA608_CTRL_EXTENDED_2 );
    if( d1 == EIA608_CTRL_EXTENDED_1 )
        d2 += EIA608_CHAR_EXTENDED_1 - EIA608_CHAR_FIRST;
    else
        d2 += EIA608_CHAR_EXTENDED_2 - EIA608_CHAR_FIRST;

    Debug(printf("[EXT %x->'%c']", d2, d2));
    /* The extended characters replace the previous one with a more
     * advanced one */
    Eia608Cursor( h, -1 );
    Eia608Write( h, d2 );
    return EIA608_STATUS_CHANGED;
}
static eia608_status_t Eia608ParseMisc( eia608_t *h, uint8_t d2 )
{
    eia608_status_t i_status = EIA608_STATUS_DEFAULT;
    eia608_mode_t proposed_mode;

    switch( d2 )
    {
    case EIA608_MISC_RCL:
        Debug(printf("[RCL]"));
        h->b_text = false;
        h->mode = EIA608_MODE_POPUP;
        break;
    case EIA608_MISC_BS:
        Debug(printf("[BS]"));
        Eia608Erase( h );
        i_status = EIA608_STATUS_CHANGED;
        break;
    case EIA608_MISC_AOF: /* reserved */
    case EIA608_MISC_AON:
        Debug(printf("[ALARM %d]", d2 - EIA608_MISC_AOF));
        break;
    case EIA608_MISC_DER:
        Debug(printf("[DER]"));
        Eia608EraseToEndOfRow( h );
        i_status = EIA608_STATUS_CHANGED;
        break;
    case EIA608_MISC_RU2:
    case EIA608_MISC_RU3:
    case EIA608_MISC_RU4:
        Debug(printf("[RU%d]", d2 - EIA608_MISC_RU2 + 2));
        h->b_text = false;
        if( Eia608RollUpRows( h ) == 0 )
        {
            /* A pop-on or paint-on caption is erased from both memories;
             * the base row is row 15 until a preamble address code says
             * otherwise */
            Eia608EraseScreen( h, true );
            Eia608EraseScreen( h, false );
            h->cursor.i_column = 0;
            h->cursor.i_row = EIA608_SCREEN_ROWS - 1;
            i_status = EIA608_STATUS_CHANGED | EIA608_STATUS_CAPTION_CLEARED;
        }

        if( d2 == EIA608_MISC_RU2 )
            proposed_mode = EIA608_MODE_ROLLUP_2;
        else if( d2 == EIA608_MISC_RU3 )
            proposed_mode = EIA608_MODE_ROLLUP_3;
        else
            proposed_mode = EIA608_MODE_ROLLUP_4;
        h->mode = proposed_mode;

        /* Fewer rows turn the top ones off at once */
        if( Eia608TrimRollUpWindow( h ) )
            i_status |= EIA608_STATUS_CHANGED;
        break;
    case EIA608_MISC_FON: /* a spacing attribute, shown as a space */
        Debug(printf("[FON]"));
        h->font |= EIA608_FONT_FLASH;
        Eia608Write( h, ' ' );
        i_status = EIA608_STATUS_CHANGED;
        break;
    case EIA608_MISC_RDC:
        Debug(printf("[RDC]"));
        h->b_text = false;
        h->mode = EIA608_MODE_PAINTON;
        break;
    case EIA608_MISC_TR:
    case EIA608_MISC_RTD: /* the data channel carries text now */
        Debug(printf(d2 == EIA608_MISC_TR ? "[TR]" : "[RTD]"));
        h->b_text = true;
        break;

    case EIA608_MISC_EDM:
        Debug(printf("[EDM]"));
        Eia608EraseScreen( h, true );
        i_status = EIA608_STATUS_CHANGED | EIA608_STATUS_CAPTION_CLEARED;
        break;
    case EIA608_MISC_CR:
        Debug(printf("[CR]"));
        Eia608RollUp(h);
        i_status = EIA608_STATUS_CHANGED;
        break;
    case EIA608_MISC_ENM:
        Debug(printf("[ENM]"));
        Eia608EraseScreen( h, false );
        break;
    case EIA608_MISC_EOC: /* flip the memories, pop-on style follows */
        Debug(printf("[EOC]"));
        h->b_text = false;
        h->i_screen = 1 - h->i_screen;
        h->mode = EIA608_MODE_POPUP;
        h->cursor.i_column = 0;
        h->cursor.i_row = 0;
        h->color = EIA608_COLOR_DEFAULT;
        h->font = EIA608_FONT_REGULAR;
        h->background = EIA608_BACKGROUND_DEFAULT;
        i_status = EIA608_STATUS_CHANGED | EIA608_STATUS_CAPTION_ENDED;
        break;
    }
    return i_status;
}
static bool Eia608ParseTab( eia608_t *h, uint8_t d2 )
{
    switch( d2 )
    {
    case EIA608_TAB_TO1:
    case EIA608_TAB_TO2:
    case EIA608_TAB_TO3:
    {
        const int i_columns = d2 - EIA608_TAB_TO1 + 1;
        Debug(printf("[TO%d]", i_columns));
        Eia608Cursor( h, i_columns );
        break;
    }
    }
    return false;
}
static eia608_status_t Eia608ParsePac( eia608_t *h, uint8_t d1, uint8_t d2 )
{
    static const int pi_row[] = {
        11, -1, 1, 2, 3, 4, 12, 13, 14, 15, 5, 6, 7, 8, 9, 10
    };
    const int i_row_index = ( (d1<<1) & 0x0e) | ( (d2>>5) & 0x01 );
    eia608_status_t i_status = EIA608_STATUS_DEFAULT;

    Debug(printf("[PAC,%d]", i_row_index));
    assert( d2 >= 0x40 && d2 <= 0x7f );

    if( pi_row[i_row_index] <= 0 )
        return EIA608_STATUS_DEFAULT;

    /* Row */
    int i_row = pi_row[i_row_index] - 1;
    const int i_rows = Eia608RollUpRows( h );
    /* The caption depth has precedence over the base row: a window that
     * does not fit above the row addressed moves down until it does, so
     * that no row of the caption is lost */
    if( i_rows > 0 && i_row < i_rows - 1 )
        i_row = i_rows - 1;
    if( i_rows > 0 && i_row != h->cursor.i_row )
    {
        /* The roll-up window follows its base row */
        Eia608MoveRollUpWindow( h, i_row );
        i_status = EIA608_STATUS_CHANGED;
    }
    else
        h->cursor.i_row = i_row;
    /* Column */
    if( d2 >= 0x60 )
        d2 -= 0x60;
    else if( d2 >= 0x40 )
        d2 -= 0x40;
    h->cursor.i_column = pac2_attribs[d2].i_column;
    h->color = pac2_attribs[d2].i_color;
    h->font  = pac2_attribs[d2].i_font;
    h->background = EIA608_BACKGROUND_DEFAULT;

    return i_status;
}

static eia608_status_t Eia608ParseData( eia608_t *h, uint8_t d1, uint8_t d2 )
{
    eia608_status_t i_status = EIA608_STATUS_DEFAULT;

    if( d1 >= (EIA608_CTRL_FIRST | EIA608_CTRL_CHANNEL2) &&
        d1 <= (EIA608_CTRL_LAST | EIA608_CTRL_CHANNEL2) )
        d1 -= EIA608_CTRL_CHANNEL2;

    /* Text mode: the data channel addresses a text screen, which is not
     * displayed. The commands that choose a caption style concern the
     * caption, and so do the two erasures, which act on its memories
     * without ending the stream of text; its cursor and its attributes
     * wait as they are */
    if( h->b_text )
    {
        if( d1 == EIA608_CTRL_MISC || d1 == EIA608_CTRL_MISC_ALT )
            switch( d2 )
            {
            case EIA608_MISC_RCL: case EIA608_MISC_RDC:
            case EIA608_MISC_RU2: case EIA608_MISC_RU3:
            case EIA608_MISC_RU4: case EIA608_MISC_TR:
            case EIA608_MISC_RTD: case EIA608_MISC_EDM:
            case EIA608_MISC_ENM: case EIA608_MISC_EOC:
                return Eia608ParseMisc( h, d2 );
            default:
                break;
            }
        return EIA608_STATUS_DEFAULT;
    }

#define ON( d2min, d2max, cmd ) do { if( d2 >= d2min && d2 <= d2max ) i_status = cmd; } while(0)
    switch( d1 )
    {
    case EIA608_CTRL_BACKGROUND:
        ON( 0x20, 0x2f, Eia608ParseBackground( h, d2 ) );
        break;
    case EIA608_CTRL_MIDROW:
        ON( 0x20, 0x2f, Eia608ParseTextAttribute( h, d2 ) );
        ON( 0x30, 0x3f, Eia608ParseDouble( h, d2 ) );
        break;
    case EIA608_CTRL_EXTENDED_1: case EIA608_CTRL_EXTENDED_2:
        ON( 0x20, 0x3f, Eia608ParseExtended( h, d1, d2 ) );
        break;
    case EIA608_CTRL_MISC: case EIA608_CTRL_MISC_ALT:
        ON( EIA608_MISC_RCL, EIA608_MISC_EOC, Eia608ParseMisc( h, d2 ) );
        break;
    case EIA608_CTRL_TAB:
        ON( EIA608_TAB_TO1, EIA608_TAB_TO3, Eia608ParseTab( h, d2 ) );
        ON( EIA608_ATTR_BT, EIA608_ATTR_FAU, Eia608ParseForeground( h, d2 ) );
        break;
    }
    if( d1 == EIA608_CTRL_BACKGROUND )
        ON( 0x40, 0x5f, Eia608ParsePac( h, d1, d2 ) );
    else if( d1 > EIA608_CTRL_FIRST && d1 <= EIA608_CTRL_LAST )
        ON( 0x40, 0x7f, Eia608ParsePac( h, d1, d2 ) );
#undef ON
    if( d1 >= EIA608_CHAR_FIRST )
    {
        Debug(printf("\033[0;33m%c", d1));
        i_status = Eia608ParseSingle( h, d1 );
        if( d2 >= EIA608_CHAR_FIRST )
        {
            Debug(printf("%c", d2));
            i_status |= Eia608ParseSingle( h, d2 );
        }
        Debug(printf("\033[0m"));
    }

    /* Ignore changes occurring to doublebuffer */
    if( h->mode == EIA608_MODE_POPUP && i_status == EIA608_STATUS_CHANGED )
        i_status = EIA608_STATUS_DEFAULT;

    return i_status;
}

static void Eia608TextUtf8( char *psz_utf8, uint8_t c ) // Returns number of bytes used
{
#define E1(c,u) { c, { u, '\0' } }
#define E2(c,u1,u2) { c, { u1, u2, '\0' } }
#define E3(c,u1,u2,u3) { c, { u1, u2, u3, '\0' } }
    static const struct {
        uint8_t c;
        char utf8[3+1];
    } c2utf8[] = {
        // Regular line-21 character set, mostly ASCII except these exceptions
        E2( 0x2a, 0xc3,0xa1), // lowercase a, acute accent
        E2( 0x5c, 0xc3,0xa9), // lowercase e, acute accent
        E2( 0x5e, 0xc3,0xad), // lowercase i, acute accent
        E2( 0x5f, 0xc3,0xb3), // lowercase o, acute accent
        E2( 0x60, 0xc3,0xba), // lowercase u, acute accent
        E2( 0x7b, 0xc3,0xa7), // lowercase c with cedilla
        E2( 0x7c, 0xc3,0xb7), // division symbol
        E2( 0x7d, 0xc3,0x91), // uppercase N tilde
        E2( 0x7e, 0xc3,0xb1), // lowercase n tilde
        E3( 0x7f, 0xe2,0x96,0x88), // solid block
        // THIS BLOCK INCLUDES THE 16 EXTENDED (TWO-BYTE) LINE 21 CHARACTERS
        // THAT COME FROM HI BYTE=0x11 AND LOW BETWEEN 0x30 AND 0x3F
        E2( 0x80, 0xc2,0xae), // Registered symbol (R)
        E2( 0x81, 0xc2,0xb0), // degree sign
        E2( 0x82, 0xc2,0xbd), // 1/2 symbol
        E2( 0x83, 0xc2,0xbf), // Inverted (open) question mark
        E3( 0x84, 0xe2,0x84,0xa2), // Trademark symbol (TM)
        E2( 0x85, 0xc2,0xa2), // Cents symbol
        E2( 0x86, 0xc2,0xa3), // Pounds sterling
        E3( 0x87, 0xe2,0x99,0xaa), // Music note
        E2( 0x88, 0xc3,0xa0), // lowercase a, grave accent
        E2( 0x89, 0xc2,0xa0), // transparent space
        E2( 0x8a, 0xc3,0xa8), // lowercase e, grave accent
        E2( 0x8b, 0xc3,0xa2), // lowercase a, circumflex accent
        E2( 0x8c, 0xc3,0xaa), // lowercase e, circumflex accent
        E2( 0x8d, 0xc3,0xae), // lowercase i, circumflex accent
        E2( 0x8e, 0xc3,0xb4), // lowercase o, circumflex accent
        E2( 0x8f, 0xc3,0xbb), // lowercase u, circumflex accent
        // THIS BLOCK INCLUDES THE 32 EXTENDED (TWO-BYTE) LINE 21 CHARACTERS
        // THAT COME FROM HI BYTE=0x12 AND LOW BETWEEN 0x20 AND 0x3F
        E2( 0x90, 0xc3,0x81), // capital letter A with acute
        E2( 0x91, 0xc3,0x89), // capital letter E with acute
        E2( 0x92, 0xc3,0x93), // capital letter O with acute
        E2( 0x93, 0xc3,0x9a), // capital letter U with acute
        E2( 0x94, 0xc3,0x9c), // capital letter U with diaeresis
        E2( 0x95, 0xc3,0xbc), // lowercase letter U with diaeresis
        E3( 0x96, 0xe2,0x80,0x98), // left single quotation mark
        E2( 0x97, 0xc2,0xa1), // inverted exclamation mark
        E1( 0x98, 0x2a), // asterisk
        E3( 0x99, 0xe2,0x80,0x99), // right single quotation mark
        E3( 0x9a, 0xe2,0x80,0x94), // em dash
        E2( 0x9b, 0xc2,0xa9), // copyright sign
        E3( 0x9c, 0xe2,0x84,0xa0), // Service mark
        E3( 0x9d, 0xe2,0x80,0xa2), // bullet
        E3( 0x9e, 0xe2,0x80,0x9c), // Quotation mark
        E3( 0x9f, 0xe2,0x80,0x9d), // Quotation mark
        E2( 0xa0, 0xc3,0x80), // uppercase A, grave accent
        E2( 0xa1, 0xc3,0x82), // uppercase A, circumflex
        E2( 0xa2, 0xc3,0x87), // uppercase C with cedilla
        E2( 0xa3, 0xc3,0x88), // uppercase E, grave accent
        E2( 0xa4, 0xc3,0x8a), // uppercase E, circumflex
        E2( 0xa5, 0xc3,0x8b), // capital letter E with diaeresis
        E2( 0xa6, 0xc3,0xab), // lowercase letter e with diaeresis
        E2( 0xa7, 0xc3,0x8e), // uppercase I, circumflex
        E2( 0xa8, 0xc3,0x8f), // uppercase I, with diaeresis
        E2( 0xa9, 0xc3,0xaf), // lowercase i, with diaeresis
        E2( 0xaa, 0xc3,0x94), // uppercase O, circumflex
        E2( 0xab, 0xc3,0x99), // uppercase U, grave accent
        E2( 0xac, 0xc3,0xb9), // lowercase u, grave accent
        E2( 0xad, 0xc3,0x9b), // uppercase U, circumflex
        E2( 0xae, 0xc2,0xab), // LEFT-POINTING DOUBLE ANGLE QUOTATION MARK
        E2( 0xaf, 0xc2,0xbb), // RIGHT-POINTING DOUBLE ANGLE QUOTATION MARK
        // THIS BLOCK INCLUDES THE 32 EXTENDED (TWO-BYTE) LINE 21 CHARACTERS
        // THAT COME FROM HI BYTE=0x13 AND LOW BETWEEN 0x20 AND 0x3F
        E2( 0xb0, 0xc3,0x83), // Uppercase A, tilde
        E2( 0xb1, 0xc3,0xa3), // Lowercase a, tilde
        E2( 0xb2, 0xc3,0x8d), // Uppercase I, acute accent
        E2( 0xb3, 0xc3,0x8c), // Uppercase I, grave accent
        E2( 0xb4, 0xc3,0xac), // Lowercase i, grave accent
        E2( 0xb5, 0xc3,0x92), // Uppercase O, grave accent
        E2( 0xb6, 0xc3,0xb2), // Lowercase o, grave accent
        E2( 0xb7, 0xc3,0x95), // Uppercase O, tilde
        E2( 0xb8, 0xc3,0xb5), // Lowercase o, tilde
        E1( 0xb9, 0x7b), // Open curly brace
        E1( 0xba, 0x7d), // Closing curly brace
        E1( 0xbb, 0x5c), // Backslash
        E1( 0xbc, 0x5e), // Caret
        E1( 0xbd, 0x5f), // Underscore
        E1( 0xbe, 0x7c), // Vertical bar
        E1( 0xbf, 0x7e), // Tilde (utf8 code unsure)
        E2( 0xc0, 0xc3,0x84), // Uppercase A, umlaut
        E2( 0xc1, 0xc3,0xa4), // Lowercase A, umlaut
        E2( 0xc2, 0xc3,0x96), // Uppercase O, umlaut
        E2( 0xc3, 0xc3,0xb6), // Lowercase o, umlaut
        E2( 0xc4, 0xc3,0x9f), // Esszett (sharp S)
        E2( 0xc5, 0xc2,0xa5), // Yen symbol
        E2( 0xc6, 0xc2,0xa4), // Currency symbol
        E2( 0xc7, 0xc2,0xa6), // Broken bar
        E2( 0xc8, 0xc3,0x85), // Uppercase A, ring
        E2( 0xc9, 0xc3,0xa5), // Lowercase A, ring
        E2( 0xca, 0xc3,0x98), // Uppercase O, slash
        E2( 0xcb, 0xc3,0xb8), // Lowercase o, slash
        E3( 0xcc, 0xe2,0x94,0x8c), // box drawings light down and right (upper left corner)
        E3( 0xcd, 0xe2,0x94,0x90), // box drawings light down and left (upper right corner)
        E3( 0xce, 0xe2,0x94,0x94), // box drawings light up and right (lower left corner)
        E3( 0xcf, 0xe2,0x94,0x98), // box drawings light up and left (lower right corner)

        E1(0,0)
    };
#undef E3
#undef E2
#undef E1

    for( size_t i = 0; i < ARRAY_SIZE(c2utf8) ; i++ )
        if( c2utf8[i].c == c ) {
            strcpy( psz_utf8, c2utf8[i].utf8 );
            return;
        }

    psz_utf8[0] = c < EIA608_CHAR_SPECIAL ? c : '?'; /* Normal : Unsupported */
    psz_utf8[1] = '\0';
}

static void Eia608Strlcat( char *d, const char *s, int i_max )
{
    if( i_max > 1 )
        strncat( d, s, i_max-1 - strnlen(d, i_max-1));
    if( i_max > 0 )
        d[i_max-1] = '\0';
}

#define CAT(t) Eia608Strlcat( psz_text, t, ARRAY_SIZE(psz_text) )

static text_segment_t * Eia608TextLine( struct eia608_screen *screen, int i_row )
{
    const uint8_t *p_char = screen->characters[i_row];
    const eia608_color_t *p_color = screen->colors[i_row];
    const eia608_font_t *p_font = screen->fonts[i_row];
    const uint8_t *p_background = screen->backgrounds[i_row];
    int i_start;
    int i_end;
    int x;
    eia608_color_t prev_color = EIA608_COLOR_DEFAULT;
    eia608_font_t prev_font = EIA608_FONT_REGULAR;
    uint8_t prev_background = EIA608_BACKGROUND_DEFAULT;

    char utf8[4];
    char psz_text[(4 * EIA608_SCREEN_COLUMNS + 1) + 1];
    psz_text[0] = '\0';

    /* The first and the last cell addressed: the indent before the text is
     * not part of the caption, nor are the empty cells after it */
    i_start = 0;
    while( i_start < EIA608_SCREEN_COLUMNS && p_char[i_start] == 0 )
        i_start++;
    i_end = EIA608_SCREEN_COLUMNS-1;
    while( i_end > i_start && p_char[i_end] == 0 )
        i_end--;

    /* */
    if( i_start > i_end ) /* Nothing to render */
        return NULL;

    text_segment_t *p_segment, *p_segments_head = p_segment = text_segment_New( NULL );
    if(!p_segment)
        return NULL;

    p_segment->style = text_style_Create( STYLE_NO_DEFAULTS );
    if(!p_segment->style)
    {
        text_segment_Delete(p_segment);
        return NULL;
    }
    /* Ensure we get a monospaced font (required for accurate positioning */
    p_segment->style->i_style_flags |= STYLE_MONOSPACED;

    /* Whether a displayed character other than a space stands before, or
     * after, a cell within its element: the spaces at the ends of an element
     * stay in the box as non-breaking ones, which the renderer does not
     * strip, the ones between characters are regular spaces. Such a space
     * keeps the background of its box only once the renderer lets a
     * non-breaking space hold its place; until then it shows the video,
     * the coloured space of a background code among them */
    bool b_char_before[EIA608_SCREEN_COLUMNS], b_char_after[EIA608_SCREEN_COLUMNS];
    for( x = 0, b_char_before[0] = false; x < EIA608_SCREEN_COLUMNS; x++ )
    {
        if( x > 0 )
            b_char_before[x] = p_char[x-1] == 0 ? false :
                               p_char[x-1] == ' ' ? b_char_before[x-1] : true;
    }
    for( x = EIA608_SCREEN_COLUMNS - 1, b_char_after[x] = false; x >= 0; x-- )
    {
        if( x < EIA608_SCREEN_COLUMNS - 1 )
            b_char_after[x] = p_char[x+1] == 0 ? false :
                              p_char[x+1] == ' ' ? b_char_after[x+1] : true;
    }

    for( x = 0; x <= i_end; x++ )
    {
        /* The empty cells, the indent and the gaps between the elements of
         * the row, are written as non-breaking spaces over the video, so
         * that the text keeps its place */
        const bool b_empty = p_char[x] == 0;
        eia608_color_t color = b_empty ? EIA608_COLOR_DEFAULT : p_color[x];
        eia608_font_t font = b_empty ? EIA608_FONT_REGULAR : p_font[x];
        uint8_t background = b_empty ? EIA608_BACKGROUND_TRANSPARENT : p_background[x];
        uint8_t c = b_empty ? EIA608_CHAR_TRANSPARENT : p_char[x];

        /* A transparent space shows the video, unless a displayed character
         * touches it and needs the box to stay legible */
        if( c == EIA608_CHAR_TRANSPARENT && !b_empty &&
            !( x > 0 && p_char[x-1] != 0 &&
               p_char[x-1] != EIA608_CHAR_TRANSPARENT ) &&
            !( x < i_end && p_char[x+1] != 0 &&
               p_char[x+1] != EIA608_CHAR_TRANSPARENT ) )
            background = EIA608_BACKGROUND_TRANSPARENT;

        if( c == ' ' && ( !b_char_before[x] || !b_char_after[x] ) )
            c = EIA608_CHAR_TRANSPARENT;

        if(font != prev_font || color != prev_color || background != prev_background)
        {
            /* The text so far keeps its style in its own segment; an empty
             * one takes the new style instead */
            if(psz_text[0] != '\0')
            {
                EnsureUTF8(psz_text);
                p_segment->psz_text = strdup(psz_text);
                psz_text[0] = '\0';
                p_segment->p_next = text_segment_New( NULL );
                p_segment = p_segment->p_next;
                if(!p_segment)
                    return p_segments_head;

                p_segment->style = text_style_Create( STYLE_NO_DEFAULTS );
                if(!p_segment->style)
                {
                    text_segment_Delete(p_segment);
                    return p_segments_head;
                }
                p_segment->style->i_style_flags |= STYLE_MONOSPACED;
            }

            /* start segment with new style */
            if(font & EIA608_FONT_ITALICS)
            {
                p_segment->style->i_style_flags |= STYLE_ITALIC;
                p_segment->style->i_features |= STYLE_HAS_FLAGS;
            }
            if(font & EIA608_FONT_UNDERLINE)
            {
                p_segment->style->i_style_flags |= STYLE_UNDERLINE;
                p_segment->style->i_features |= STYLE_HAS_FLAGS;
            }
            if(font & EIA608_FONT_FLASH)
            {
                /* The updater turns the foreground alpha over at each
                 * phase without declaring it, and freetype takes an alpha
                 * from a segment only when the segment declares one: the
                 * text stands steady until the renderer declares the alpha
                 * of the off phase */
                p_segment->style->i_style_flags |= STYLE_BLINK_FOREGROUND;
                p_segment->style->i_features |= STYLE_HAS_FLAGS;
            }

            if(color != EIA608_COLOR_DEFAULT)
            {
                p_segment->style->i_font_color = rgi_eia608_colors[color];
                p_segment->style->i_features |= STYLE_HAS_FONT_COLOR;
            }

            if(background != EIA608_BACKGROUND_DEFAULT)
            {
                p_segment->style->i_background_color = rgi_eia608_backgrounds[background & 7];
                p_segment->style->i_background_alpha =
                    (background & EIA608_BACKGROUND_TRANSPARENT) ? STYLE_ALPHA_TRANSPARENT :
                    (background & EIA608_BACKGROUND_SEMI) ? 0x80 : STYLE_ALPHA_OPAQUE;
                p_segment->style->i_style_flags |= STYLE_BACKGROUND;
                p_segment->style->i_features |= STYLE_HAS_BACKGROUND_COLOR |
                                                STYLE_HAS_BACKGROUND_ALPHA |
                                                STYLE_HAS_FLAGS;
            }
        }

        Eia608TextUtf8( utf8, c );
        CAT( utf8 );

        /* */
        prev_font = font;
        prev_color = color;
        prev_background = background;
    }

#undef CAT

    if( p_segment )
    {
        assert(!p_segment->psz_text); // shouldn't happen
        EnsureUTF8(psz_text);
        p_segment->psz_text = strdup(psz_text);
    }

    return p_segments_head;
}

/* The automatic erasure of the caption on screen, once its stop has passed.
 * CTA-608-E Annex C.9 prefers that only the displayed memory be erased, so
 * the caption that the service is loading lives through it */
static void Eia608Expire( eia608_t *h )
{
    Eia608EraseScreen( h, true );
}
/* Whether the displayed screen holds a caption */
static bool Eia608IsDisplayed( const eia608_t *h )
{
    for( int i = 0; i < EIA608_SCREEN_ROWS; i++ )
    {
        if( h->screen[h->i_screen].row_used[i] )
            return true;
    }
    return false;
}

static void Eia608FillUpdaterRegions( subtext_updater_sys_t *p_updater, eia608_t *h )
{
    struct eia608_screen *screen = &h->screen[h->i_screen];
    substext_updater_region_t *p_region = &p_updater->region;

    /* Every row is a region of its own, placed at its fifteenth of the
     * caption area: the rows' pitch is the grid's, not the text renderer's
     * line height */
    for( int i = 0; i < EIA608_SCREEN_ROWS; i++ )
    {
        if( !screen->row_used[i] )
            continue;

        text_segment_t *p_segments = Eia608TextLine( screen, i );
        if( !p_segments )
            continue;

        if( p_region->p_segments )
        {
            substext_updater_region_t *p_newregion;
            p_newregion = SubpictureUpdaterSysRegionNew();
            if( !p_newregion )
            {
                text_segment_ChainDelete( p_segments );
                return;
            }
            /* Copy defaults */
            p_newregion->align = p_region->align;
            p_newregion->inner_align = p_region->inner_align;
            p_newregion->flags = p_region->flags;
            SubpictureUpdaterSysRegionAdd( p_region, p_newregion );
            p_region = p_newregion;
        }

        p_region->origin.y = (float) i / EIA608_SCREEN_ROWS;
        p_region->flags |= UPDT_REGION_ORIGIN_Y_IS_RATIO;
        p_region->p_segments = p_segments;
    }
}

/* */
static void Eia608Init( eia608_t *h, int i_field )
{
    memset( h, 0, sizeof(*h) );

    /* */
    h->i_channel = -1;
    h->i_field = i_field;

    h->i_screen = 0;
    Eia608ClearScreen( h, 0 );
    Eia608ClearScreen( h, 1 );

    /* Cursor for writing text */
    h->cursor.i_column = 0;
    h->cursor.i_row = 0;

    h->last.d1 = 0x00;
    h->last.d2 = 0x00;
    h->mode = EIA608_MODE_POPUP;
    h->color = EIA608_COLOR_DEFAULT;
    h->font = EIA608_FONT_REGULAR;
}
static eia608_status_t Eia608Parse( eia608_t *h, int i_channel_selected, const uint8_t data[2] )
{
    const uint8_t d1 = data[0] & EIA608_DATA_BITS;
    const uint8_t d2 = data[1] & EIA608_DATA_BITS;
    eia608_status_t i_screen_status = EIA608_STATUS_DEFAULT;

    /* Ignore padding (parity check are sometimes invalid on them); an
     * encoder inserts null pairs to align a two-byte control code with the
     * frame, so padding may stand between the two copies of a code */
    if( d1 == 0 && d2 == 0 )
        return EIA608_STATUS_DEFAULT;

    /* A control code is acted upon at once and the copy that follows in the
     * next frame is ignored. Whatever else comes in between, a dropped
     * pair, characters or a pair of the other data channel, ends the
     * expectation: the same code after that is a new command */
    const uint8_t last_d1 = h->last.d1;
    const uint8_t last_d2 = h->last.d2;
    h->last.d1 = 0x00;
    h->last.d2 = 0x00;

    if( !Eia608ParseChannel( h, data, last_d1 != 0x00 ) )
        return EIA608_STATUS_DEFAULT;
    if( h->i_channel != i_channel_selected )
        return EIA608_STATUS_DEFAULT;
    //fprintf( stderr, "CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC %x %x\n", data[0], data[1] );

    if( d1 >= EIA608_CHAR_FIRST )
        i_screen_status = Eia608ParseData( h, d1,d2 );
    else if( d1 >= EIA608_CTRL_FIRST )
    {
        if( d1 != last_d1 || d2 != last_d2 )
        {
            i_screen_status = Eia608ParseData( h, d1,d2 );
            h->last.d1 = d1;
            h->last.d2 = d2;
        }
    }
    else if( ( d1 >= EIA608_XDS_CLASS_FIRST && d1 <= EIA608_XDS_CLASS_LAST ) ||
             d1 == EIA608_XDS_END )
    {
        /* XDS block / End of XDS block */
    }
    /* The pair belonged to the channel, whatever it did: the stream still
     * carries data for it, unless it is Text mode data */
    if( h->b_text )
        return i_screen_status;
    return i_screen_status | EIA608_STATUS_DATA;
}
