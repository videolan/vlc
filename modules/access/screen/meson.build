if get_option('screen').allowed()
  # XCB screen grab
  if xcb_dep.found() and xcb_shm_dep.found() and xcb_composite_dep.found()
      vlc_modules += {
          'name' : 'xcb_screen',
          'sources' : files('xcb.c'),
          'dependencies' : [xcb_dep, xcb_shm_dep, xcb_composite_dep],
          'plugin_dir' : 'access',
      }
  endif

  if have_wayland
    screenshooter_header = custom_target('screenshooter-client-header',
        input: 'screenshooter.xml',
        output: 'screenshooter-client-protocol.h',
        command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@'],
    )
    screenshooter_code = custom_target('screenshooter-code',
        input: 'screenshooter.xml',
        output: 'screenshooter-protocol.c',
        command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@'],
    )
    vlc_modules += {
        'name' : 'wl_screenshooter',
        'sources' : [files('wayland.c'), screenshooter_header, screenshooter_code],
        'include_directories' : include_directories('.'),
        'dependencies' : [wayland_deps[0], m_lib],
        'plugin_dir' : 'access',
    }
  endif

  # screen
  if host_system == 'windows' or have_osx
    screen_files = files(
      'screen.c',
      'screen.h'
    )

    screen_deps = []
    screen_cppargs = []
    screen_link_with = []

    if host_system == 'windows'
      screen_name = 'screen_win'
      screen_files += files('dxgi.cpp')
      screen_deps += [cc.find_library('d3d11')]
      if have_win_desktop
        screen_files += files('win32.c')
        screen_deps += [cc.find_library('gdi32')]
      endif
      screen_cppargs += libcom_cppflags
      screen_link_with += d3d11_common_lib
    else
      screen_name = 'screen'
      screen_files += files('mac.c')
      applicationservices_dep = dependency('ApplicationServices', required: true)
      screen_deps += [applicationservices_dep]
    endif

    vlc_modules += {
        'name' : screen_name,
        'sources' : screen_files,
        'dependencies' : screen_deps,
        'cpp_args' : screen_cppargs,
        'link_with' : screen_link_with,
        'plugin_dir' : 'access',
    }
  endif
endif
