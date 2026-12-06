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

static CFIndex getFreeTypeFaceIndex(vlc_font_select_t *fs, const char *psz_filePath,
                                    const char *psz_postScriptName)
{
    const coretext_faces_t *p_faces = getFacesInFontFile(fs, psz_filePath);
    if (p_faces == NULL)
        return kCFNotFound;

    const coretext_face_t *p_face;
    vlc_vector_foreach_ref(p_face, &p_faces->vec) {
        if (p_face->psz_name != NULL && !strcmp(p_face->psz_name, psz_postScriptName))
            return p_face->i_index;
    }
    return p_faces->i_faces == 1 ? 0 : kCFNotFound;
}

static CFIndex getFontIndexInFontFile(vlc_font_select_t *fs, const char* psz_filePath, const char* psz_family) {
    CFIndex index = kCFNotFound;
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault, (const UInt8 *)psz_filePath, strlen(psz_filePath), false);
    if (url == NULL) {
        return kCFNotFound;
    }
    CFArrayRef fontDescriptors = CTFontManagerCreateFontDescriptorsFromURL(url);
    if (fontDescriptors == NULL) {
        CFRelease(url);
        return kCFNotFound;
    }
    CFIndex numberOfFontDescriptors = CFArrayGetCount(fontDescriptors);
    CFStringRef targetFontName = CFStringCreateWithCString(kCFAllocatorDefault, psz_family, kCFStringEncodingUTF8);
    if (targetFontName == NULL) {
        CFRelease(fontDescriptors);
        CFRelease(url);
        return kCFNotFound;
    }

    for (CFIndex i = 0; i < numberOfFontDescriptors; i++) {
        CTFontDescriptorRef descriptor = (CTFontDescriptorRef)CFArrayGetValueAtIndex(fontDescriptors, i);
        CFStringRef familyName = (CFStringRef)CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute);
        CFStringRef fontName = (CFStringRef)CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute);
        CFStringRef displayName = (CFStringRef)CTFontDescriptorCopyAttribute(descriptor, kCTFontDisplayNameAttribute);

        if (CFStringCompare(targetFontName, familyName, kCFCompareCaseInsensitive) == kCFCompareEqualTo ||
            CFStringCompare(targetFontName, fontName, kCFCompareCaseInsensitive) == kCFCompareEqualTo ||
            CFStringCompare(targetFontName, displayName, kCFCompareCaseInsensitive) == kCFCompareEqualTo) {
            char *psz_fontName = FromCFString(fontName, kCFStringEncodingUTF8);
            if (psz_fontName != NULL)
                index = getFreeTypeFaceIndex(fs, psz_filePath, psz_fontName);
            free(psz_fontName);
        }

        CFRelease(familyName);
        CFRelease(fontName);
        CFRelease(displayName);

        if (index != kCFNotFound) {
            break;
        }
    }
    CFRelease(targetFontName);
    CFRelease(fontDescriptors);
    CFRelease(url);
    return index;
}

static void addNewFontToFamily(vlc_font_select_t *fs, CTFontDescriptorRef iter, char *path, vlc_family_t *p_family, int index)
{
    int i_flags = 0;
    CFDictionaryRef fontTraits = CTFontDescriptorCopyAttribute(iter, kCTFontTraitsAttribute);
    CFNumberRef trait = CFDictionaryGetValue(fontTraits, kCTFontWeightTrait);
    float traitValue = 0.;
    CFNumberGetValue(trait, kCFNumberFloatType, &traitValue);
    if( traitValue > 0.23 )
        i_flags |= VLC_FONT_FLAG_BOLD;
    trait = CFDictionaryGetValue(fontTraits, kCTFontSlantTrait);
    traitValue = 0.;
    CFNumberGetValue(trait, kCFNumberFloatType, &traitValue);
    if( traitValue > 0.03 )
        i_flags |= VLC_FONT_FLAG_ITALIC;

#ifndef NDEBUG
    CFStringRef name = CTFontDescriptorCopyAttribute(iter, kCTFontNameAttribute);
    char *psz_name = name ? FromCFString(name, kCFStringEncodingUTF8) : 0;
    msg_Dbg(fs->p_obj, "New font: (%s) %x path '%s'", psz_name, i_flags, path);
    free(psz_name);
    if(name)
        CFRelease(name);
#else
    VLC_UNUSED(fs);
#endif
    NewFont(path, index, i_flags, p_family);

    CFRelease(fontTraits);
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
    { "system-ui", ".applesystemuifont" },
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

    char *path = NULL;

    /* create a new family object */
    p_family = NewFamily(fs, psz_lcname, &fs->p_families, &fs->family_map, psz_lcname);
    if (unlikely(!p_family)) {
        goto end;
    }

    for (CFIndex i = 0; i < numberOfFoundFontDescriptions; i++) {
        CTFontDescriptorRef iter = CFArrayGetValueAtIndex(matchedFontDescriptions, i);
        path = getPathForFontDescription(iter);

        /* check if the path is empty, which can happen in rare circumstances */
        if (path == NULL || *path == '\0') {
            FREENULL(path);
            continue;
        }

        /* get the index of the font family in the font file */
        CFIndex fontIndex = getFontIndexInFontFile(fs, path, psz_lcname);
        if (fontIndex == kCFNotFound) {
            FREENULL(path);
            continue;
        }

        addNewFontToFamily(fs, iter, path, p_family, fontIndex);
    }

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
    CFStringRef postScriptFallbackFontname = NULL;
    CTFontDescriptorRef fallbackFontDescriptor = NULL;
    char *psz_lc_fallback = NULL;
    char *psz_fontPath = NULL;

    CFStringRef familyName = CFStringCreateWithCString(kCFAllocatorDefault,
                                                       psz_lcname,
                                                       kCFStringEncodingUTF8);
    CTFontRef font = CTFontCreateWithName(familyName, 0, NULL);
    uint32_t littleEndianCodePoint = OSSwapHostToLittleInt32(codepoint);
    CFStringRef codepointString = CFStringCreateWithBytes(kCFAllocatorDefault,
                                                          (const UInt8 *)&littleEndianCodePoint,
                                                          sizeof(littleEndianCodePoint),
                                                          kCFStringEncodingUTF32LE,
                                                          false);
    CTFontRef fallbackFont = CTFontCreateForString(font, codepointString, CFRangeMake(0,1));
    CFStringRef fallbackFontFamilyName = CTFontCopyFamilyName(fallbackFont);

    /* create a new family object */
    char *psz_fallbackFamilyName = FromCFString(fallbackFontFamilyName, kCFStringEncodingUTF8);
    if (psz_fallbackFamilyName == NULL) {
        msg_Warn(fs->p_obj, "Failed to convert font family name CFString to C string");
        goto done;
    }
#ifndef NDEBUG
    msg_Dbg(fs->p_obj, "Will deploy fallback font '%s'", psz_fallbackFamilyName);
#endif

    psz_lc_fallback = LowercaseDup(psz_fallbackFamilyName);

    p_family = vlc_dictionary_value_for_key(&fs->family_map, psz_lc_fallback);
    if (p_family) {
        i_ret = VLC_SUCCESS;
        goto done;
    }

    p_family = NewFamily(fs, psz_lc_fallback, &fs->p_families, &fs->family_map, psz_lc_fallback);
    if (unlikely(!p_family)) {
        goto done;
    }

    postScriptFallbackFontname = CTFontCopyPostScriptName(fallbackFont);
    fallbackFontDescriptor = CTFontDescriptorCreateWithNameAndSize(postScriptFallbackFontname, 0.);
    psz_fontPath = getPathForFontDescription(fallbackFontDescriptor);

    /* check if the path is empty, which can happen in rare circumstances */
    if (psz_fontPath == NULL || *psz_fontPath == '\0') {
        i_ret = VLC_SUCCESS;
        goto done;
    }

    /* get the index of the font family in the font file */
    CFIndex fontIndex = getFontIndexInFontFile(fs, psz_fontPath, psz_fallbackFamilyName);
    if (fontIndex == kCFNotFound) {
        goto done;
    }

    addNewFontToFamily(fs, fallbackFontDescriptor, strdup(psz_fontPath), p_family, fontIndex);

    i_ret = VLC_SUCCESS;

done:
    CFRelease(familyName);
    CFRelease(font);
    CFRelease(codepointString);
    CFRelease(fallbackFont);
    CFRelease(fallbackFontFamilyName);
    free(psz_fallbackFamilyName);
    free(psz_lc_fallback);
    free(psz_fontPath);
    if (postScriptFallbackFontname != NULL)
        CFRelease(postScriptFallbackFontname);
    if (fallbackFontDescriptor != NULL)
        CFRelease(fallbackFontDescriptor);

    *pp_result = p_family;
    return i_ret;
}
