vdpau_option = get_option('vdpau').require(x11_dep.found(),
    error_message: 'VDPAU requires X11')
vdpau_dep = dependency('vdpau', version: '>= 0.6', required: vdpau_option)
if not vdpau_dep.found()
    subdir_done()
endif

# The helper loads the VDPAU driver at runtime.
vdpau_headers = vdpau_dep.partial_dependency(compile_args: true, includes: true)
libvlc_vdpau = library('vlc_vdpau',
    files('vlc_vdpau.c'),
    include_directories: vlc_include_dirs,
    dependencies: [vdpau_headers, x11_dep, dl_lib],
    version: '0.0.0',
    install: true,
    install_dir: pkglibdir_path,
)
vlc_private_libs += libvlc_vdpau

vlc_modules += {
    'name' : 'vdpau_instance',
    'sources' : files('device.c'),
    'dependencies' : [vdpau_headers, x11_dep],
    'link_with' : [libvlc_vdpau],
    'plugin_dir' : 'vdpau',
}

foreach filter : ['adjust', 'chroma', 'deinterlace', 'sharpen']
    vlc_modules += {
        'name' : 'vdpau_' + filter,
        'sources' : files(filter + '.c', 'picture.c'),
        'dependencies' : [vdpau_headers],
        'link_with' : [libvlc_vdpau],
        'plugin_dir' : 'vdpau',
    }
endforeach

# libavcodec can be built without VDPAU
have_avcodec_vdpau = avcodec_dep.found() and avutil_dep.found() and cc.has_function(
    'av_vdpau_bind_context', dependencies: [avcodec_dep])

vlc_modules += {
    'name' : 'vdpau_avcodec',
    'sources' : files('avcodec.c', 'picture.c'),
    'dependencies' : [vdpau_headers, avcodec_dep, avutil_dep],
    'link_with' : [libvlc_vdpau],
    'plugin_dir' : 'vdpau',
    'enabled' : have_avcodec_vdpau,
}

vlc_modules += {
    'name' : 'glinterop_vdpau',
    'sources' : files('../../video_output/opengl/interop_vdpau.c', 'picture.c'),
    'dependencies' : [vdpau_headers, opengl_dep, x11_dep, dl_lib],
    'link_with' : [libvlc_vdpau],
    'plugin_dir' : 'video_output',
    'enabled' : opengl_dep.found(),
}
