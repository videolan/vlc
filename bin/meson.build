# Do we build the main VLC binary?
vlc_option = get_option('vlc').require(
    (host_system != 'darwin' or have_osx) and not have_win_store and host_system != 'android',
    error_message: 'The VLC executable is not available on this platform')
build_vlc = vlc_option.allowed()

if build_vlc
    vlc_sources = []
    vlc_cargs = []

    vlc_deps = [m_lib, dl_lib, threads_dep]

    if host_system == 'darwin'
        vlc_sources += ['darwinvlc.m']
        vlc_deps += corefoundation_dep
        if have_osx
            vlc_deps += dependency('Cocoa', required: true)
        endif
    elif host_system == 'windows'
        vlc_sources += ['winvlc.c']
        vlc_deps += cc.find_library('ole32', required: true)
        vlc_deps += cc.find_library('uuid', required: true)
    else
        vlc_sources += ['vlc.c', 'override.c']
        if have_dbus
            vlc_cargs += '-DHAVE_DBUS'
        endif
        if x11_dep.found()
            vlc_deps += [x11_dep]
        endif
    endif

    vlc_win_extra = []
    if host_system == 'windows'
        vlc_rc = configure_file(
            input: 'vlc_win32_rc.rc.in',
            output: 'vlc_win32_rc.rc',
            configuration: rc_conf,
            install: false,
        )

        vlc_manifest = configure_file(
            input: files('../extras/package/win32/vlc.exe.manifest.in'),
            output: 'vlc.exe.manifest',
            configuration: rc_conf,
        )

        vlc_win_extra = windows_rc.compile_resources(
            vlc_rc,
            include_directories: [
                vlc_src_root / 'share/icons',
            ],
            depend_files: [vlc_manifest],
        )
    endif

    executable('vlc',
        vlc_sources + vlc_win_extra,
        link_with: [libvlc, libvlccore],
        link_args: gc_sections_linkargs,
        include_directories: [vlc_include_dirs],
        dependencies: vlc_deps,
        c_args: vlc_cargs,
        install: true,
        install_dir: bindir_path,
        win_subsystem: 'windows'
    )

    vlc_top_builddir_def = '-DTOP_BUILDDIR="@0@"'.format(vlc_build_root)
    vlc_top_srcdir_def = '-DTOP_SRCDIR="@0@"'.format(vlc_src_root)

    vlc_static = executable('vlc-static',
        vlc_sources,
        link_with: [libvlc, libvlccore],
        link_args: gc_sections_linkargs,
        include_directories: [vlc_include_dirs],
        dependencies: vlc_deps,
        c_args: vlc_cargs + [vlc_top_builddir_def, vlc_top_srcdir_def],
        objc_args: [vlc_top_builddir_def, vlc_top_srcdir_def],
        win_subsystem: 'windows'
    )

    vlc_cache_gen_dep = executable('vlc-cache-gen',
        ['cachegen.c'] + vlc_win_extra,
        link_with: [vlc_libcompat, libvlc],
        link_args: gc_sections_linkargs,
        include_directories: [vlc_include_dirs],
        install: true,
        install_dir: pkglibexecdir_path,
    )

    if not meson.is_cross_build() or find_program('exe_wrapper', required: false).found()
    plugins_dat  = custom_target('plugins.dat',
        # `vlc_cache_gen_dep.full_path()` doesn't work since the executable is not built yet.
        # `vlc_cache_gen_dep` creates a build order dependency.
        command: [vlc_cache_gen_dep, meson.global_build_root() / 'modules'],
        # ninja command will be `ninja bin/plugins.dat`
        output: 'plugins.dat',
        depends: vlc_plugins_targets_array,
        build_by_default: not meson.is_cross_build(),
    )
    endif

    vlc_preparser_sources = [
      'preparser/main.c',
      'preparser/cmdline.c',
      'preparser/cmdline.h',
      '../src/config/getopt.c',
      '../src/config/jaro_winkler.c',
    ]

    executable('vlc-preparser',
        vlc_preparser_sources + vlc_win_extra,
        link_with: [libvlc, libvlccore, vlc_libcompat],
        link_args: gc_sections_linkargs,
        include_directories: [vlc_include_dirs],
        dependencies: vlc_deps,
        install: true,
        install_dir: pkglibexecdir_path,
        win_subsystem: 'windows'
    )

    vlc_preparser_static_dep = executable('vlc-preparser-static',
        vlc_preparser_sources + vlc_win_extra,
        link_with: [libvlc, libvlccore, vlc_libcompat],
        link_args: gc_sections_linkargs,
        include_directories: [vlc_include_dirs],
        dependencies: vlc_deps,
        c_args: [vlc_top_builddir_def, vlc_top_srcdir_def],
        objc_args: [vlc_top_builddir_def, vlc_top_srcdir_def],
        install_dir: pkglibexecdir_path,
        win_subsystem: 'windows'
    )

endif
