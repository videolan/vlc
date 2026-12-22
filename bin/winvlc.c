/*****************************************************************************
 * winvlc.c: the Windows VLC media player
 *****************************************************************************
 * Copyright (C) 1998-2011 the VideoLAN team
 *
 * Authors: Vincent Seguin <seguin@via.ecp.fr>
 *          Samuel Hocevar <sam@zoy.org>
 *          Gildas Bazin <gbazin@videolan.org>
 *          Derk-Jan Hartman <hartman at videolan dot org>
 *          Lots of other people, see the libvlc AUTHORS file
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
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#ifndef UNICODE
#define UNICODE
#endif

/* For the COM server below: needed before any Windows header */
#define COBJMACROS   /* C macros to call COM methods (IFoo_Method) */
#define CONST_VTABLE /* COM vtables are const */

#include <vlc/vlc.h>
#include <windows.h>
#include <shellapi.h>

#include <fcntl.h>
#include <io.h>
#include <shlobj.h>

#include "../lib/libvlc_internal.h"

#ifdef HAVE_BREAKPAD
void CheckCrashDump( const wchar_t* crashdump_path );
void* InstallCrashHandler( const wchar_t* crashdump_path );
void ReleaseCrashHandler( void* handler );
#endif

static char *FromWide (const wchar_t *wide)
{
    size_t len;
    len = WideCharToMultiByte (CP_UTF8, 0, wide, -1, NULL, 0, NULL, NULL);

    char *out = (char *)malloc (len);
    if (out)
        WideCharToMultiByte (CP_UTF8, 0, wide, -1, out, len, NULL, NULL);
    return out;
}

static void PrioritizeSystem32(void)
{
#if _WIN32_WINNT < _WIN32_WINNT_WIN8
    BOOL (WINAPI *SetProcessMitigationPolicy)(PROCESS_MITIGATION_POLICY, PVOID, SIZE_T);
    HINSTANCE h_Kernel32 = GetModuleHandle(TEXT("kernel32.dll"));
    if ( !h_Kernel32 )
        return;
    SetProcessMitigationPolicy = (BOOL (WINAPI *)(PROCESS_MITIGATION_POLICY, PVOID, SIZE_T))
                                   GetProcAddress(h_Kernel32, "SetProcessMitigationPolicy");
    if (SetProcessMitigationPolicy == NULL)
        return;
#endif
    PROCESS_MITIGATION_IMAGE_LOAD_POLICY m = { .Flags = 0 };
    m.PreferSystem32Images = 1;
    SetProcessMitigationPolicy( ProcessImageLoadPolicy, &m, sizeof( m ) );
}

static void vlc_kill(void *data)
{
    HANDLE *semp = data;

    ReleaseSemaphore(*semp, 1, NULL);
}

/* COM server for the Explorer actions, at the end of this file */
static char **RunVerbServer(size_t *count, const char **option);

/* "-Embedding" or "/Embedding": added by COM when it starts a local server */
static BOOL IsEmbeddingArg(const wchar_t *arg)
{
    return (arg[0] == L'-' || arg[0] == L'/') && !_wcsicmp(arg + 1, L"Embedding");
}

int WINAPI WinMain( HINSTANCE hInstance, HINSTANCE hPrevInstance,
                    LPSTR lpCmdLine,
                    int nCmdShow )
{
    int argc;

    /* VLC does not change the thread locale, so gettext/libintil will use the
     * user default locale as reference. */
    /* gettext versions 0.18-0.18.1 will use the Windows Vista locale name
     * if the GETTEXT_MUI environment variable is set. If not set or if running
     * on Windows 2000/XP/2003 an hard-coded language ID list is used. This
     * putenv() call may become redundant with later versions of gettext. */
    putenv("GETTEXT_MUI=1");
#ifdef TOP_BUILDDIR
    putenv("VLC_PLUGIN_PATH=Z:"TOP_BUILDDIR"/modules");
    putenv("VLC_DATA_PATH=Z:"TOP_SRCDIR"/share");
#endif

#ifndef NDEBUG
    /* Disable stderr buffering. Indeed, stderr can be buffered on Windows (if
     * connected to a pipe). */
    setvbuf (stderr, NULL, _IONBF, BUFSIZ);
#endif

    HeapSetInformation(NULL, HeapEnableTerminationOnCorruption, NULL, 0);

    /* Enable DEP */
    SetProcessDEPPolicy(PROCESS_DEP_ENABLE);

    /* Do NOT load any library from cwd. */
    SetDllDirectory(TEXT(""));

    /***
     * The LoadLibrary* calls from the modules and the 3rd party code
     * will search in SYSTEM32 only
     * */
    SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32);
    /***
     * Load DLLs from system32 before any other folder (when possible)
     */
    PrioritizeSystem32();

    /* Args */
    wchar_t **wargv = CommandLineToArgvW (GetCommandLine (), &argc);
    if (wargv == NULL)
        return 1;

    /* "vlc.exe -Embedding": started by Explorer through COM, the files to
     * open come from the COM server and not from the command line */
    char **files = NULL;           /* files given by Explorer */
    size_t files_count = 0;
    const char *files_option = NULL; /* libvlc option of the action, or NULL */
    BOOL embedding = FALSE;
    for (int i = 1; i < argc; i++)
        if (IsEmbeddingArg(wargv[i]))
            embedding = TRUE;

    if (embedding)
    {
        files = RunVerbServer(&files_count, &files_option);
        if (files == NULL || files_count == 0)
            return 0;
    }

    char **argv = malloc((argc + 5 + files_count) * sizeof (*argv));
    if (argv == NULL)
        return 1;
    BOOL crash_handling = TRUE;
    int j = 0;
    WCHAR *lang = NULL;

    argv[j++] = strdup("--media-library");
    argv[j++] = strdup("--no-ignore-config");
    if (embedding)
    {
        argv[j++] = strdup("--started-from-file");
        if (files_option != NULL)
            argv[j++] = strdup(files_option);
    }
    for (int i = 1; i < argc; i++)
    {
        if (IsEmbeddingArg(wargv[i]))
            continue; /* COM flag, not for libvlc */
        if(!wcscmp(wargv[i], L"--no-crashdump"))
        {
            crash_handling = FALSE;
            continue; /* don't give argument to libvlc */
        }
        if (!wcsncmp(wargv[i], L"--language", 10) )
        {
            if (i < argc - 1 && wcsncmp( wargv[i + 1], L"--", 2 ))
                lang = _wcsdup (wargv[++i]);
            continue;
        }

        argv[j++] = FromWide (wargv[i]);
    }

    /* Files from Explorer, after the options */
    for (size_t i = 0; i < files_count; i++)
        argv[j++] = files[i];
    free(files);

    argc = j;
    argv[argc] = NULL;
    LocalFree (wargv);

    /* Out of memory for one of the arguments */
    for (int i = 0; i < argc; i++)
        if (argv[i] == NULL)
            return 1;

#ifdef HAVE_BREAKPAD
    void* eh = NULL;
    if(crash_handling)
    {
        PWSTR copath;
        if( S_OK != SHGetKnownFolderPath(&FOLDERID_RoamingAppData, KF_FLAG_CREATE, 0, &copath) )
            fprintf( stderr, "Can't open the vlc conf PATH\n" );
        else
        {
            const size_t pathlen = wcslen( copath );
            wchar_t *path = malloc( ( pathlen + wcslen(L"\\vlc\\crashdump") + 1 ) * sizeof(*path) );
            if ( path != NULL)
            {
                memcpy( path, copath, pathlen * sizeof(*path) );
                memcpy( &path[pathlen], L"\\vlc\\crashdump", (wcslen(L"\\vlc\\crashdump") + 1)  * sizeof(*path) );
                CheckCrashDump( path );
                eh = InstallCrashHandler( path );
                free( path );
            }
            CoTaskMemFree( copath );
        }
    }
#else
    (void)crash_handling;
#endif

    _setmode( _fileno( stdin ), _O_BINARY ); /* Needed for pipes */

    /* */
    if (!lang)
    {
        HKEY h_key;
        if( RegOpenKeyEx( HKEY_CURRENT_USER, TEXT("Software\\VideoLAN\\VLC\\"), 0, KEY_READ, &h_key )
                == ERROR_SUCCESS )
        {
            WCHAR szData[256];
            DWORD len = 256;
            if( RegQueryValueEx( h_key, TEXT("Lang"), NULL, NULL, (LPBYTE) &szData, &len ) == ERROR_SUCCESS )
                lang = _wcsdup( szData );
        }
    }

    if (lang && wcsncmp( lang, L"auto", 4 ) )
    {
        char tmp[11];
        snprintf(tmp, 11, "LANG=%ls", lang);
        putenv(tmp);
    }
    free(lang);

    /* Initialize libvlc */
    libvlc_instance_t *vlc;
    vlc = libvlc_new (argc, (const char **)argv);
    if (vlc != NULL)
    {
        HANDLE sem = CreateSemaphore(NULL, 0, 1, NULL);

        libvlc_SetExitHandler(vlc->p_libvlc_int, vlc_kill, &sem);
        libvlc_set_app_id (vlc, "org.VideoLAN.VLC", PACKAGE_VERSION,
                           PACKAGE_NAME);
        libvlc_set_user_agent (vlc, "VLC media player", "VLC/"PACKAGE_VERSION);
        libvlc_InternalAddIntf (vlc->p_libvlc_int, NULL);
        libvlc_InternalPlay (vlc->p_libvlc_int);

        WaitForSingleObject(sem, INFINITE);
        CloseHandle(sem);

        libvlc_release (vlc);
    }
    else
        MessageBox (NULL, TEXT("VLC media player could not start.\n"
                    "Either the command line options were invalid or no plugins were found.\n"),
                    TEXT("VLC media player"),
                    MB_OK|MB_ICONERROR);


#ifdef HAVE_BREAKPAD
    ReleaseCrashHandler( eh );
#endif
    for (int i = 0; i < argc; i++)
        free (argv[i]);
    free (argv);

    (void)hInstance; (void)hPrevInstance; (void)lpCmdLine; (void)nCmdShow;
    return 0;
}

#include <shobjidl.h> /* IExecuteCommand, IShellItemArray, IFolderView */
#include <shlguid.h>  /* SID_STopLevelBrowser */

/*****************************************************************************
 * COM server for the Windows Explorer actions (verbs)
 *****************************************************************************
 * When the user opens files from Explorer (double-click, "Play with VLC",
 * "Add to playlist"), Explorer starts one vlc.exe per selected file,
 * limited to 100 files and in a random order, unless the action is
 * handled by a COM class.
 *
 * The installer registers those actions with our COM class (DelegateExecute).
 * Explorer starts a single "vlc.exe -Embedding", and
 * gives it the complete list of selected files through COM, to go around
 * the 100 files limitation.
 ****************************************************************************/

/* Class ID of our COM class: {564C4320-6D65-6469-6120-706C61796572}
 * Must match VLC_VERB_CLSID in the NSIS installer */
static const CLSID CLSID_VLCVerb =
    { 0x564c4320, 0x6d65, 0x6469, { 0x61, 0x20, 0x70, 0x6c, 0x61, 0x79, 0x65, 0x72 } };

/* Class ID for the MSI: {564C4320-6D65-6469-6120-4D5349202020}
 * Must match VerbClsid in the MSI.
 * Each installer has its class, to remove only its own on uninstall,
 * and because "open" always plays with the MSI */
static const CLSID CLSID_VLCVerbMSI =
    { 0x564c4320, 0x6d65, 0x6469, { 0x61, 0x20, 0x4d, 0x53, 0x49, 0x20, 0x20, 0x20 } };

/* Single COM object: one activation per process */
static struct
{
    /* COM interfaces, called by Explorer */
    IExecuteCommand       command;    /* Runs the verb */
    IObjectWithSelection  selection;  /* Receives the selected files */
    IObjectWithSite       site;       /* Receives the Explorer window (view order) */
    IInitializeCommand    verb_name;  /* Receives the verb name (play, enqueue) */
    IClassFactory         factory;    /* Lets COM get this object */
    IClassFactory         factory_msi; /* Same, for the class of the MSI */
    DWORD                 cookie;     /* Registration of factory */
    DWORD                 cookie_msi; /* Registration of factory_msi */
    LONG                  refs;       /* Reference count */
    BOOL                  created;    /* Object already given to Explorer */

    IShellItemArray      *items;      /* Selected files */
    IUnknown             *explorer;   /* Explorer window */

    const char           *option;     /* libvlc option */
    char                **files;      /* File paths */
    size_t                count;      /* Number of files */
} verb;

/* IUnknown::QueryInterface override */
static HRESULT Verb_QI(REFIID riid, void **ppv)
{
    if (IsEqualIID(riid, &IID_IUnknown) || IsEqualIID(riid, &IID_IExecuteCommand))
        *ppv = &verb.command;
    else if (IsEqualIID(riid, &IID_IObjectWithSelection))
        *ppv = &verb.selection;
    else if (IsEqualIID(riid, &IID_IObjectWithSite))
        *ppv = &verb.site;
    else if (IsEqualIID(riid, &IID_IInitializeCommand))
        *ppv = &verb.verb_name;
    else
    {
        *ppv = NULL;
        return E_NOINTERFACE;
    }

    InterlockedIncrement(&verb.refs);
    return S_OK;
}

/* IUnknown::Release */
static ULONG Verb_Release(void)
{
    const ULONG refs = InterlockedDecrement(&verb.refs);
    if (refs == 0)
        PostQuitMessage(0); /* Ends RunVerbServer() */
    return refs;
}

/* IUnknown methods of each interface */
#define VERB_IUNKNOWN(name, T) \
static HRESULT STDMETHODCALLTYPE name##_QI(T *i, REFIID r, void **p) { (void)i; return Verb_QI(r, p); } \
static ULONG STDMETHODCALLTYPE name##_AddRef(T *i) { (void)i; return InterlockedIncrement(&verb.refs); } \
static ULONG STDMETHODCALLTYPE name##_Release(T *i) { (void)i; return Verb_Release(); }
VERB_IUNKNOWN(Command, IExecuteCommand)
VERB_IUNKNOWN(Selection, IObjectWithSelection)
VERB_IUNKNOWN(Site, IObjectWithSite)
VERB_IUNKNOWN(VerbName, IInitializeCommand)

/* Unused IExecuteCommand setters */
#define VERB_UNUSED_SETTER(name, type) \
static HRESULT STDMETHODCALLTYPE name(IExecuteCommand *i, type v) { (void)i; (void)v; return S_OK; }
VERB_UNUSED_SETTER(Command_SetKeyState, DWORD)
VERB_UNUSED_SETTER(Command_SetParameters, LPCWSTR)
VERB_UNUSED_SETTER(Command_SetPosition, POINT)
VERB_UNUSED_SETTER(Command_SetShowWindow, int)
VERB_UNUSED_SETTER(Command_SetNoShowUI, BOOL)
VERB_UNUSED_SETTER(Command_SetDirectory, LPCWSTR)

/* Selection of the Explorer view, in view order */
static IShellItemArray *GetViewOrderedSelection(void)
{
    IServiceProvider *sp;
    IShellBrowser *browser;
    IShellView *view;
    IFolderView *fview;
    IShellItemArray *items = NULL;

    /* Site -> top-level browser */
    if (verb.explorer == NULL ||
        FAILED(IUnknown_QueryInterface(verb.explorer, &IID_IServiceProvider,
                                       (void **)&sp)))
        return NULL;

    HRESULT hr = IServiceProvider_QueryService(sp, &SID_STopLevelBrowser,
                                               &IID_IShellBrowser, (void **)&browser);
    IServiceProvider_Release(sp);
    if (FAILED(hr))
        return NULL;

    /* Browser -> active view */
    hr = IShellBrowser_QueryActiveShellView(browser, &view);
    IShellBrowser_Release(browser);
    if (FAILED(hr))
        return NULL;

    hr = IShellView_QueryInterface(view, &IID_IFolderView, (void **)&fview);
    IShellView_Release(view);
    if (FAILED(hr))
        return NULL;

    /* Selected items, in view order */
    IFolderView_Items(fview, SVGIO_SELECTION | SVGIO_FLAG_VIEWORDER,
                      &IID_IShellItemArray, (void **)&items);
    IFolderView_Release(fview);
    return items;
}

/* Items -> UTF-8 paths, n is their number. Fails when out of memory */
static HRESULT ItemsToPaths(IShellItemArray *items, DWORD count,
                            char **paths, size_t *n)
{
    HRESULT hr = S_OK;

    *n = 0;
    for (DWORD i = 0; i < count && SUCCEEDED(hr); i++)
    {
        IShellItem *item;
        wchar_t *name;

        if (FAILED(IShellItemArray_GetItemAt(items, i, &item)))
            continue;

        /* Path, or URL for non-filesystem items */
        if (SUCCEEDED(IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &name)) ||
            SUCCEEDED(IShellItem_GetDisplayName(item, SIGDN_URL, &name)))
        {
            char *const path = FromWide(name);
            if (path != NULL)
                paths[(*n)++] = path;
            else
                hr = E_OUTOFMEMORY;
            CoTaskMemFree(name);
        }
        IShellItem_Release(item);
    }
    return hr;
}

static void FreePaths(char **paths, size_t count)
{
    for (size_t i = 0; i < count; i++)
        free(paths[i]);
    free(paths);
}

static int ComparePaths(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

/* Same paths, in any order */
static BOOL SamePaths(char *const *a, char *const *b, size_t count)
{
    char **sorted = malloc(2 * count * sizeof (*sorted));
    if (sorted == NULL)
        return FALSE;

    memcpy(sorted, a, count * sizeof (*sorted));
    memcpy(sorted + count, b, count * sizeof (*sorted));
    qsort(sorted, count, sizeof (*sorted), ComparePaths);
    qsort(sorted + count, count, sizeof (*sorted), ComparePaths);

    BOOL same = TRUE;
    for (size_t i = 0; same && i < count; i++)
        same = !strcmp(sorted[i], sorted[count + i]);

    free(sorted);
    return same;
}

/* Reorders verb.files as in the Explorer view.
 * The view can show another selection than the one of the action:
 * only its order is used, and only if it has the same files. */
static void UseViewOrder(DWORD items_count)
{
    DWORD view_count = 0;

    IShellItemArray *ordered = GetViewOrderedSelection();
    if (ordered == NULL)
        return;

    char **paths = NULL;
    size_t count = 0;
    HRESULT hr = E_FAIL;
    if (SUCCEEDED(IShellItemArray_GetCount(ordered, &view_count)) &&
        view_count == items_count &&
        (paths = calloc(view_count + 1, sizeof (*paths))) != NULL)
        hr = ItemsToPaths(ordered, view_count, paths, &count);
    IShellItemArray_Release(ordered);

    if (paths == NULL)
        return;

    if (SUCCEEDED(hr) && count == verb.count &&
        SamePaths(verb.files, paths, count))
    {
        FreePaths(verb.files, verb.count);
        verb.files = paths;
    }
    else
        FreePaths(paths, count);
}

/* IExecuteCommand::Execute: selection -> verb.files */
static HRESULT STDMETHODCALLTYPE Command_Execute(IExecuteCommand *iface)
{
    DWORD count = 0;
    (void)iface;

    if (verb.files != NULL || verb.items == NULL ||
        FAILED(IShellItemArray_GetCount(verb.items, &count)))
        return E_UNEXPECTED;

    verb.files = calloc(count + 1, sizeof (*verb.files));
    if (verb.files == NULL)
        return E_OUTOFMEMORY;
    if (FAILED(ItemsToPaths(verb.items, count, verb.files, &verb.count)))
    {   /* Do not open a part of the selection */
        FreePaths(verb.files, verb.count);
        verb.files = NULL;
        verb.count = 0;
        return E_OUTOFMEMORY;
    }

    /* The selection has the focused item first: use the view order.
     * A single file has no order. */
    if (verb.count > 1)
        UseViewOrder(count);

    return verb.count > 0 ? S_OK : E_FAIL;
}

/* IObjectWithSelection::SetSelection */
static HRESULT STDMETHODCALLTYPE Selection_Set(IObjectWithSelection *i, IShellItemArray *items)
{
    (void)i;

    if (verb.items != NULL)
        IShellItemArray_Release(verb.items);
    if ((verb.items = items) != NULL)
        IShellItemArray_AddRef(items);
    return S_OK;
}

/* IObjectWithSelection::GetSelection */
static HRESULT STDMETHODCALLTYPE Selection_Get(IObjectWithSelection *i, REFIID r, void **p)
{
    (void)i;

    *p = NULL;
    return verb.items ? IShellItemArray_QueryInterface(verb.items, r, p) : E_FAIL;
}

/* IObjectWithSite::SetSite */
static HRESULT STDMETHODCALLTYPE Site_Set(IObjectWithSite *i, IUnknown *site)
{
    (void)i;

    if (verb.explorer != NULL)
        IUnknown_Release(verb.explorer);
    if ((verb.explorer = site) != NULL)
        IUnknown_AddRef(site);
    return S_OK;
}

/* IObjectWithSite::GetSite */
static HRESULT STDMETHODCALLTYPE Site_Get(IObjectWithSite *i, REFIID r, void **p)
{
    (void)i;

    *p = NULL;
    return verb.explorer ? IUnknown_QueryInterface(verb.explorer, r, p) : E_FAIL;
}

/* IInitializeCommand::Initialize: Explorer tells which verb the user chose.
 * The verb names are the registry keys written by the installer. */
static HRESULT STDMETHODCALLTYPE VerbName_Set(IInitializeCommand *i, LPCWSTR name,
                                              IPropertyBag *bag)
{
    (void)i; (void)bag;

    if (name == NULL)
        return S_OK;

    if (!_wcsicmp(name, L"PlayWithVLC"))            /* "Play with VLC" */
        verb.option = "--no-playlist-enqueue";
    else if (!_wcsicmp(name, L"AddToPlaylistVLC") || /* "Add to playlist" */
             !_wcsicmp(name, L"enqueue"))            /* same, from the MSI */
        verb.option = "--playlist-enqueue";
    /* "Open": keep the default of the class */

    return S_OK;
}

/* IClassFactory, static: not refcounted */
static HRESULT STDMETHODCALLTYPE Factory_QI(IClassFactory *i, REFIID r, void **p)
{
    if (!IsEqualIID(r, &IID_IUnknown) && !IsEqualIID(r, &IID_IClassFactory))
    {
        *p = NULL;
        return E_NOINTERFACE;
    }

    *p = i;
    return S_OK;
}

static ULONG STDMETHODCALLTYPE Factory_AddRef(IClassFactory *i) { (void)i; return 2; }
static ULONG STDMETHODCALLTYPE Factory_Release(IClassFactory *i) { (void)i; return 1; }

/* IClassFactory::CreateInstance: the single object, given only once.
 * Another Explorer action gets another vlc.exe (REGCLS_SINGLEUSE). */
static HRESULT STDMETHODCALLTYPE Factory_CreateInstance(IClassFactory *i, IUnknown *outer,
                                                REFIID r, void **p)
{
    *p = NULL;
    if (outer != NULL)
        return CLASS_E_NOAGGREGATION;
    if (verb.created)
        return CLASS_E_CLASSNOTAVAILABLE;

    const HRESULT hr = Verb_QI(r, p);
    if (FAILED(hr))
        return hr;
    verb.created = TRUE;

    /* The single object is taken: stop serving the other class.
     * "open" always plays with the MSI, and follows the user preference
     * with NSIS */
    if (i == &verb.factory_msi)
    {
        verb.option = "--no-playlist-enqueue";
        CoRevokeClassObject(verb.cookie);
    }
    else
        CoRevokeClassObject(verb.cookie_msi);

    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Factory_LockServer(IClassFactory *i, BOOL lock)
{
    (void)i; (void)lock;
    return S_OK;
}

/* Vtables */
static const IExecuteCommandVtbl command_vtbl = {
    Command_QI, Command_AddRef, Command_Release,
    Command_SetKeyState, Command_SetParameters, Command_SetPosition, Command_SetShowWindow,
    Command_SetNoShowUI, Command_SetDirectory, Command_Execute,
};
static const IObjectWithSelectionVtbl selection_vtbl = {
    Selection_QI, Selection_AddRef, Selection_Release,
    Selection_Set, Selection_Get,
};
static const IObjectWithSiteVtbl site_vtbl = {
    Site_QI, Site_AddRef, Site_Release,
    Site_Set, Site_Get,
};
static const IInitializeCommandVtbl verb_name_vtbl = {
    VerbName_QI, VerbName_AddRef, VerbName_Release,
    VerbName_Set,
};
static const IClassFactoryVtbl factory_vtbl = {
    Factory_QI, Factory_AddRef, Factory_Release, Factory_CreateInstance, Factory_LockServer,
};

/* Serve the COM class until Explorer releases the object, or for 20s if
 * Explorer never asks for it.
 * Returns the paths (count entries) or NULL, option is the libvlc option. */
static char **RunVerbServer(size_t *count, const char **option)
{
    verb.command.lpVtbl = &command_vtbl;
    verb.selection.lpVtbl = &selection_vtbl;
    verb.site.lpVtbl = &site_vtbl;
    verb.verb_name.lpVtbl = &verb_name_vtbl;
    verb.factory.lpVtbl = &factory_vtbl;
    verb.factory_msi.lpVtbl = &factory_vtbl;

    if (FAILED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE)))
        return NULL;

    /* COM does not tell for which class it started us: serve both */
    const HRESULT hr = CoRegisterClassObject(&CLSID_VLCVerb,
                                    (IUnknown *)&verb.factory,
                                    CLSCTX_LOCAL_SERVER, REGCLS_SINGLEUSE,
                                    &verb.cookie);
    const HRESULT hr_msi = CoRegisterClassObject(&CLSID_VLCVerbMSI,
                                    (IUnknown *)&verb.factory_msi,
                                    CLSCTX_LOCAL_SERVER, REGCLS_SINGLEUSE,
                                    &verb.cookie_msi);
    if (SUCCEEDED(hr) || SUCCEEDED(hr_msi))
    {
        const UINT_PTR timer = SetTimer(NULL, 0, 20 * 1000, NULL);
        MSG msg;

        /* COM calls are delivered by the message loop.
         * The timeout is for a server that nobody uses: once Explorer has
         * the object, the last Release() ends the loop.
         * Without the timer, do not wait: nothing would end it */
        while (timer != 0 && GetMessage(&msg, NULL, 0, 0) > 0 &&
               !(msg.message == WM_TIMER && msg.hwnd == NULL &&
                 msg.wParam == timer && !verb.created))
            DispatchMessage(&msg);

        KillTimer(NULL, timer);
    }
    if (SUCCEEDED(hr))
        CoRevokeClassObject(verb.cookie);
    if (SUCCEEDED(hr_msi))
        CoRevokeClassObject(verb.cookie_msi);

    if (verb.items != NULL)
        IShellItemArray_Release(verb.items);
    if (verb.explorer != NULL)
        IUnknown_Release(verb.explorer);
    CoUninitialize();

    *count = verb.count;
    *option = verb.option;
    return verb.files;
}
