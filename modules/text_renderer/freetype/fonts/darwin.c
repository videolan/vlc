/*****************************************************************************
 * darwin.c : Put text on the video, using freetype2
 *****************************************************************************
 * Copyright (C) 2015 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne@videolan.org>
 *          Jean-Baptiste Kempf <jb@videolan.org>
 *          Salah-Eddin Shaban <salshaaban@gmail.com>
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
 * along with this program; if not, write to the Free Software Foundation, Inc.,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

/*****************************************************************************
 * Preamble
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_filter.h>                                      /* filter_sys_t */
#include <vlc_charset.h>                                     /* FromCFString */

#include <CoreFoundation/CoreFoundation.h>
#include <CoreText/CoreText.h>

#include "../platform_fonts.h"
#include "backends.h"

#include FT_MULTIPLE_MASTERS_H
#include FT_SFNT_NAMES_H
#include FT_TRUETYPE_IDS_H

static char* getPathForFontDescription(CTFontDescriptorRef fontDescriptor)
{
    CFURLRef url = CTFontDescriptorCopyAttribute(fontDescriptor, kCTFontURLAttribute);
    if (url == NULL)
        return NULL;
    CFStringRef path = CFURLCopyFileSystemPath(url, kCFURLPOSIXPathStyle);
    if (path == NULL) {
        CFRelease(url);
        return NULL;
    }
    char *retPath = FromCFString(path, kCFStringEncodingUTF8);
    CFRelease(path);
    CFRelease(url);
    return retPath;
}

typedef struct
{
    char *psz_name;
    int i_index;
    int i_flags;
} coretext_face_t;

typedef struct
{
    struct VLC_VECTOR(coretext_face_t) vec;
    int i_faces;
} coretext_faces_t;

void CoreText_FreeFaces(void *p_item, void *p_obj)
{
    VLC_UNUSED(p_obj);
    coretext_faces_t *p_faces = p_item;
    coretext_face_t *p_face;
    vlc_vector_foreach_ref(p_face, &p_faces->vec)
        free(p_face->psz_name);
    vlc_vector_destroy(&p_faces->vec);
    free(p_faces);
}

static char *getPostScriptName(FT_Face face)
{
    const char *psz_name = FT_Get_Postscript_Name(face);
    if (psz_name != NULL)
        return strdup(psz_name);

    FT_UInt i_names = FT_Get_Sfnt_Name_Count(face);
    for (FT_UInt i = 0; i < i_names; i++) {
        FT_SfntName name;
        if (!FT_Get_Sfnt_Name(face, i, &name) &&
            name.platform_id == TT_PLATFORM_APPLE_UNICODE &&
            name.name_id == TT_NAME_ID_PS_NAME)
            return FromCharset("UTF-16BE", name.string, name.string_len);
    }
    return NULL;
}

static const coretext_faces_t *getFacesInFontFile(vlc_font_select_t *fs, const char *psz_filePath)
{
    coretext_faces_t *p_faces = vlc_dictionary_value_for_key(&fs->fontfile_map, psz_filePath);
    if (p_faces != NULL)
        return p_faces;

    p_faces = malloc(sizeof(*p_faces));
    if (unlikely(p_faces == NULL))
        return NULL;
    vlc_vector_init(&p_faces->vec);

    int i_faces = 1;
    for (int i = 0; i < i_faces; i++) {
        FT_Face face = doLoadFace(fs->p_filter, psz_filePath, i);
        if (face == NULL) {
            if (i == 0)
                goto error;
            continue;
        }
        i_faces = face->num_faces;
        int i_instances = face->style_flags >> 16;
        int i_flags = 0;
        if (face->style_flags & FT_STYLE_FLAG_BOLD)
            i_flags |= VLC_FONT_FLAG_BOLD;
        if (face->style_flags & FT_STYLE_FLAG_ITALIC)
            i_flags |= VLC_FONT_FLAG_ITALIC;
        for (int j = 0; j <= i_instances; j++) {
#if FREETYPE_VERSION >= MAKE_VERSION(2,9,0)
            if (j > 0 && FT_Set_Named_Instance(face, j))
                continue;
#else
            if (j > 0)
                break;
#endif
            coretext_face_t entry = {
                .psz_name = getPostScriptName(face),
                .i_index = (j << 16) | i,
                .i_flags = i_flags,
            };
            if (!vlc_vector_push(&p_faces->vec, entry)) {
                free(entry.psz_name);
                FT_Done_Face(face);
                goto error;
            }
        }
        FT_Done_Face(face);
    }
    p_faces->i_faces = i_faces;

    vlc_dictionary_insert(&fs->fontfile_map, psz_filePath, p_faces);
    return p_faces;

error:
    CoreText_FreeFaces(p_faces, NULL);
    return NULL;
}

static const coretext_face_t *getFaceByPostScriptName(vlc_font_select_t *fs, const char *psz_filePath,
                                                      const char *psz_postScriptName)
{
    const coretext_faces_t *p_faces = getFacesInFontFile(fs, psz_filePath);
    if (p_faces == NULL)
        return NULL;

    const coretext_face_t *p_face;
    vlc_vector_foreach_ref(p_face, &p_faces->vec) {
        if (p_face->psz_name != NULL && !strcmp(p_face->psz_name, psz_postScriptName))
            return p_face;
    }
    return p_faces->i_faces == 1 ? &p_faces->vec.data[0] : NULL;
}

static const coretext_face_t *getFaceForDescriptor(vlc_font_select_t *fs, const char *psz_filePath,
                                                   CTFontDescriptorRef descriptor)
{
    CFStringRef fontName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute);
    if (fontName == NULL)
        return NULL;
    char *psz_fontName = FromCFString(fontName, kCFStringEncodingUTF8);
    CFRelease(fontName);
    if (psz_fontName == NULL)
        return NULL;
    const coretext_face_t *p_face = getFaceByPostScriptName(fs, psz_filePath, psz_fontName);
    free(psz_fontName);
    return p_face;
}

static void addNewFontToFamily(vlc_font_select_t *fs, char *path, vlc_family_t *p_family,
                               const coretext_face_t *p_face)
{
#ifndef NDEBUG
    msg_Dbg(fs->p_obj, "New font: (%s) %x path '%s'", p_face->psz_name, p_face->i_flags, path);
#else
    VLC_UNUSED(fs);
#endif
    NewFont(path, p_face->i_index, p_face->i_flags, p_family);
}

static void addDescriptorToFamily(vlc_font_select_t *fs, CTFontDescriptorRef descriptor,
                                  vlc_family_t *p_family)
{
    char *path = getPathForFontDescription(descriptor);
    const coretext_face_t *p_face = NULL;
    if (path != NULL && *path != '\0')
        p_face = getFaceForDescriptor(fs, path, descriptor);
    if (p_face != NULL)
        addNewFontToFamily(fs, path, p_family, p_face);
    else
        free(path);
}

static const struct
{
    const char *psz_generic;
    const char *psz_local;
}
CoreTextGenericMapping[] =
{
    { "cursive",   "apple chancery" },
//    { "emoji",     "" },
//    { "fangsong",     "" },
    { "fantasy",   "papyrus" },
    { "monospace", "courier" },
    { "sans",      "helvetica" },
    { "sans-serif","helvetica" },
    { "serif",     "times" },
//    { "math",     "" },
//    { "ui-monospace",     "" },
//    { "ui-rounded",     "" },
//    { "ui-serif",     "" },
//    { "ui-sans-serif",     "" },
};

static const char *CoreText_TranslateGenericFamily(const char *psz_family)
{
    for( size_t i=0; i<ARRAY_SIZE(CoreTextGenericMapping); i++ )
    {
        if( !strcasecmp( CoreTextGenericMapping[i].psz_generic, psz_family ) )
            return CoreTextGenericMapping[i].psz_local;
    }
    return psz_family;
}

static float ScoreCTFontMatchResults(CTFontDescriptorRef desc)
{
    float score = 0.0;
    float value;
    CFDictionaryRef fontTraits = CTFontDescriptorCopyAttribute(desc, kCTFontTraitsAttribute);
    if(fontTraits)
    {
        CFNumberRef trait = CFDictionaryGetValue(fontTraits, kCTFontWeightTrait);
        if(trait)
        {
            CFNumberGetValue(trait, kCFNumberFloatType, &value);
            if(value < 0)
                score -= value;
            else if(value > 0.23)
                score += value - 0.23;
        }

        trait = CFDictionaryGetValue(fontTraits, kCTFontWidthTrait);
        if(trait)
        {
            CFNumberGetValue(trait, kCFNumberFloatType, &value);
            score += fabs(value);
        }

        CFRelease(fontTraits);
    }
    return score;
}

static CFComparisonResult SortCTFontMatchResults(CTFontDescriptorRef desc1,
                                                 CTFontDescriptorRef desc2, void *ctx)
{
    VLC_UNUSED(ctx);
    float score1 = ScoreCTFontMatchResults(desc1);
    float score2 = ScoreCTFontMatchResults(desc2);
    if(score1 <= score2)
        return (score1 == score2) ? kCFCompareEqualTo : kCFCompareLessThan;
    else
        return kCFCompareGreaterThan;
}

static int CoreText_GetSystemFamily(vlc_font_select_t *fs, const char *psz_lcname,
                                    const vlc_family_t **pp_result)
{
    CTFontRef systemFont = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
    if (systemFont == NULL)
        return VLC_EGENERIC;

    vlc_family_t *p_family = NewFamily(fs, psz_lcname, &fs->p_families,
                                       &fs->family_map, psz_lcname);
    if (unlikely(!p_family)) {
        CFRelease(systemFont);
        return VLC_EGENERIC;
    }

    CTFontRef fonts[] = {
        systemFont,
        CTFontCreateCopyWithSymbolicTraits(systemFont, 0, NULL,
                                           kCTFontItalicTrait, kCTFontItalicTrait),
    };
    for (size_t i = 0; i < ARRAY_SIZE(fonts); i++) {
        if (fonts[i] == NULL)
            continue;
        CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(fonts[i]);
        addDescriptorToFamily(fs, descriptor, p_family);
        CFRelease(descriptor);
        CFRelease(fonts[i]);
    }

    *pp_result = p_family;
    return VLC_SUCCESS;
}

int CoreText_GetFamily(vlc_font_select_t *fs, const char *psz_lcname,
                       const vlc_family_t **pp_result)
{
    int i_ret = VLC_EGENERIC;

    if (unlikely(psz_lcname == NULL)) {
        return VLC_EGENERIC;
    }

    psz_lcname = CoreText_TranslateGenericFamily(psz_lcname);

    /* let's double check if we have parsed this family already */
    vlc_family_t *p_family = vlc_dictionary_value_for_key(&fs->family_map, psz_lcname);
    if (p_family) {
        *pp_result = p_family;
        return VLC_SUCCESS;
    }

    if (!strcmp(psz_lcname, "system-ui"))
        return CoreText_GetSystemFamily(fs, psz_lcname, pp_result);

    CTFontCollectionRef coreTextFontCollection = NULL;
    CFArrayRef matchedFontDescriptions = NULL;

    /* we search for family name, display name and name to find them all */
    CFStringRef attributeNames[] = {
        kCTFontFamilyNameAttribute,
        kCTFontDisplayNameAttribute,
        kCTFontNameAttribute,
    };
    CTFontDescriptorRef coreTextFontDescriptors[ARRAY_SIZE(attributeNames)];
    CFMutableDictionaryRef coreTextAttributes[ARRAY_SIZE(attributeNames)];

#ifndef NDEBUG
    msg_Dbg(fs->p_obj, "Creating new family for '%s'", psz_lcname);
#endif

    CFStringRef familyName = CFStringCreateWithCString(kCFAllocatorDefault,
                                                       psz_lcname,
                                                       kCFStringEncodingUTF8);
    if (familyName == NULL)
        return VLC_EGENERIC;
    for (size_t x = 0; x < ARRAY_SIZE(attributeNames); x++) {
        coreTextAttributes[x] = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, NULL);
        CFDictionaryAddValue(coreTextAttributes[x], attributeNames[x], familyName);
        coreTextFontDescriptors[x] = CTFontDescriptorCreateWithAttributes(coreTextAttributes[x]);
    }

    CFArrayRef coreTextFontDescriptorsArray = CFArrayCreate(kCFAllocatorDefault,
                                                            (const void **)&coreTextFontDescriptors,
                                                            ARRAY_SIZE(attributeNames), NULL);

    CFDictionaryRef collectionOptions = CFDictionaryCreate(kCFAllocatorDefault,
                                                           (const void **)&kCTFontCollectionRemoveDuplicatesOption,
                                                           (const void **)&kCFBooleanTrue, 1,
                                                           &kCFTypeDictionaryKeyCallBacks,
                                                           &kCFTypeDictionaryValueCallBacks);
    coreTextFontCollection = CTFontCollectionCreateWithFontDescriptors(coreTextFontDescriptorsArray,
                                                                       collectionOptions);
    if (collectionOptions != NULL)
        CFRelease(collectionOptions);
    if (coreTextFontCollection == NULL) {
        msg_Warn(fs->p_obj,"CTFontCollectionCreateWithFontDescriptors (1) failed!");
        goto end;
    }

    matchedFontDescriptions = CTFontCollectionCreateMatchingFontDescriptorsSortedWithCallback(
          coreTextFontCollection, SortCTFontMatchResults, fs);
    if (matchedFontDescriptions == NULL) {
        msg_Warn(fs->p_obj, "CTFontCollectionCreateMatchingFontDescriptors (2) failed!");
        goto end;
    }

    CFIndex numberOfFoundFontDescriptions = CFArrayGetCount(matchedFontDescriptions);

    /* create a new family object */
    p_family = NewFamily(fs, psz_lcname, &fs->p_families, &fs->family_map, psz_lcname);
    if (unlikely(!p_family)) {
        goto end;
    }

    for (CFIndex i = 0; i < numberOfFoundFontDescriptions; i++)
        addDescriptorToFamily(fs, CFArrayGetValueAtIndex(matchedFontDescriptions, i), p_family);

    i_ret = VLC_SUCCESS;

end:
    if (matchedFontDescriptions != NULL) {
        CFRelease(matchedFontDescriptions);
    }
    if (coreTextFontCollection != NULL) {
        CFRelease(coreTextFontCollection);
    }

    for (size_t x = 0; x < ARRAY_SIZE(attributeNames); x++) {
        CFRelease(coreTextAttributes[x]);
        CFRelease(coreTextFontDescriptors[x]);
    }

    CFRelease(coreTextFontDescriptorsArray);
    CFRelease(familyName);

    *pp_result = p_family;
    return i_ret;
}

int CoreText_GetFallbacks(vlc_font_select_t *fs, const char *psz_lcname,
                          uni_char_t codepoint, vlc_family_t **pp_result)
{
    int i_ret = VLC_EGENERIC;
    if (unlikely(psz_lcname == NULL)) {
        return VLC_EGENERIC;
    }

    psz_lcname = CoreText_TranslateGenericFamily(psz_lcname);

    vlc_family_t *p_family = NULL;
    CTFontDescriptorRef fallbackFontDescriptor = NULL;
    char *psz_lc_fallback = NULL;
    char *psz_fontPath = NULL;

    CTFontRef font;
    if (!strcmp(psz_lcname, "system-ui")) {
        font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
    } else {
        CFStringRef familyName = CFStringCreateWithCString(kCFAllocatorDefault,
                                                           psz_lcname,
                                                           kCFStringEncodingUTF8);
        if (familyName == NULL)
            return VLC_EGENERIC;
        font = CTFontCreateWithName(familyName, 0, NULL);
        CFRelease(familyName);
    }
    if (font == NULL)
        return VLC_EGENERIC;
    uint32_t littleEndianCodePoint = OSSwapHostToLittleInt32(codepoint);
    CFStringRef codepointString = CFStringCreateWithBytes(kCFAllocatorDefault,
                                                          (const UInt8 *)&littleEndianCodePoint,
                                                          sizeof(littleEndianCodePoint),
                                                          kCFStringEncodingUTF32LE,
                                                          false);
    if (codepointString == NULL) {
        CFRelease(font);
        return VLC_EGENERIC;
    }
    CTFontRef fallbackFont = CTFontCreateForString(font, codepointString,
                                                   CFRangeMake(0, CFStringGetLength(codepointString)));
    CFStringRef fallbackFontFamilyName = CTFontCopyFamilyName(fallbackFont);

    /* create a new family object */
    char *psz_fallbackFamilyName = FromCFString(fallbackFontFamilyName, kCFStringEncodingUTF8);
    if (psz_fallbackFamilyName == NULL) {
        msg_Warn(fs->p_obj, "Failed to convert font family name CFString to C string");
        goto done;
    }

    psz_lc_fallback = LowercaseDup(psz_fallbackFamilyName);

    p_family = vlc_dictionary_value_for_key(&fs->family_map, psz_lc_fallback);
    if (p_family) {
        i_ret = VLC_SUCCESS;
        goto done;
    }

    fallbackFontDescriptor = CTFontCopyFontDescriptor(fallbackFont);
    psz_fontPath = getPathForFontDescription(fallbackFontDescriptor);

    /* check if the path is empty, which can happen in rare circumstances */
    if (psz_fontPath == NULL || *psz_fontPath == '\0') {
        i_ret = VLC_SUCCESS;
        goto done;
    }

    /* get the index of the font family in the font file */
    const coretext_face_t *p_face = getFaceForDescriptor(fs, psz_fontPath, fallbackFontDescriptor);
    if (p_face == NULL) {
        goto done;
    }

#ifndef NDEBUG
    msg_Dbg(fs->p_obj, "Will deploy fallback font '%s'", psz_fallbackFamilyName);
#endif

    p_family = NewFamily(fs, psz_lc_fallback, &fs->p_families, &fs->family_map, psz_lc_fallback);
    if (unlikely(!p_family)) {
        goto done;
    }

    addNewFontToFamily(fs, strdup(psz_fontPath), p_family, p_face);

    i_ret = VLC_SUCCESS;

done:
    CFRelease(font);
    CFRelease(codepointString);
    CFRelease(fallbackFont);
    CFRelease(fallbackFontFamilyName);
    free(psz_fallbackFamilyName);
    free(psz_lc_fallback);
    free(psz_fontPath);
    if (fallbackFontDescriptor != NULL)
        CFRelease(fallbackFontDescriptor);

    *pp_result = p_family;
    return i_ret;
}
