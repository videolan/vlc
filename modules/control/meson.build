# Dummy interface module
vlc_modules += {
    'name' : 'dummy',
    'sources' : files('dummy.c'),
    'plugin_dir' : 'control',
}

# Gestures
vlc_modules += {
    'name' : 'gestures',
    'sources' : files('gestures.c'),
    'plugin_dir' : 'control',
}

# Hotkeys
vlc_modules += {
    'name' : 'hotkeys',
    'sources' : files('hotkeys.c'),
    'dependencies' : [m_lib],
    'plugin_dir' : 'control',
}

# XXX: netsync disabled, move current code to new playlist/player and add a
#      way to control the output clock from the player
# vlc_modules += {
#     'name' : 'netsync',
#     'sources' : files('netsync.c'),
#     'dependencies' : [socket_libs],
#     'plugin_dir' : 'control',
# }

# LIRC infrared remote control
lirc_lib = cc.find_library('lirc_client', has_headers: ['lirc/lirc_client.h'],
    required: get_option('lirc'))
if lirc_lib.found() and cc.has_function('lirc_init',
        prefix: '#include <lirc/lirc_client.h>', dependencies: lirc_lib,
        required: get_option('lirc'))
    vlc_modules += {
        'name' : 'lirc',
        'sources' : files('lirc.c'),
        'dependencies' : [lirc_lib],
        'plugin_dir' : 'control',
    }
endif

# Remote control
vlc_modules += {
    'name' : 'rc',
    'sources' : files(
        'cli/player.c',
        'cli/playlist.c',
        'cli/cli.c',
        'cli/cli.h'
    ),
    'dependencies' : [socket_libs, m_lib],
    'plugin_dir' : 'control',
}

# XCB hotkeys
if xcb_dep.found() and xcb_keysyms_dep.found()
    vlc_modules += {
        'name' : 'xcb_hotkeys',
        'sources' : files('globalhotkeys/xcb.c'),
        'dependencies' : [xcb_dep, xcb_keysyms_dep],
        'plugin_dir' : 'control',
    }
endif

# libvlc_motion
vlc_motion_deps = []
vlc_motion_cflags = []
vlc_motion_sources = [
    'motionlib.c',
]

if host_system == 'darwin'
  vlc_motion_cflags += ['-fconstant-cfstrings']
endif

vlc_motion_lib = static_library('vlc_motion',
    vlc_motion_sources,
    c_args: vlc_motion_cflags,
    include_directories: vlc_include_dirs,
    dependencies: vlc_motion_deps
)

# DBUS
if dbus_dep.found()
    vlc_modules += {
        'name' : 'dbus',
        'sources' : files(
            'dbus/dbus_root.c',
            'dbus/dbus_player.c',
            'dbus/dbus_tracklist.c',
            'dbus/dbus.c',
        ),
        'dependencies' : [dbus_dep, m_lib],
        'plugin_dir' : 'control',
    }
endif

if host_system == 'windows' and have_win_desktop

    # NT service control
    vlc_modules += {
        'name' : 'ntservice',
        'sources' : files('ntservice.c'),
        'plugin_dir' : 'control',
    }

    # Windows hotkeys control
    vlc_modules += {
        'name' : 'win_hotkeys',
        'sources' : files('globalhotkeys/win32.c'),
        'plugin_dir' : 'control',
    }

    # Windows message control
    vlc_modules += {
        'name' : 'win_msg',
        'sources' : files('win_msg.c'),
        'plugin_dir' : 'control',
    }

endif
