#
# Demux modules
#

# Common Xiph metadata library
xiph_meta_lib = static_library('xiph_metadata',
    sources: files('xiph_metadata.c', '../meta_engine/ID3Pictures.h'),
    include_directories: [vlc_include_dirs],
    install: false,
    pic: true
)

# FLAC demux
vlc_modules += {
    'name' : 'flacsys',
    'sources' : files('flac.c'),
    'include_directories' : include_directories('../packetizer'),
    'link_with' : [xiph_meta_lib],
    'plugin_dir' : 'demux',
}

# OGG demux
ogg_dep = dependency('ogg', version: '>= 1.0', required: get_option('ogg'))
ogg_deps = [ogg_dep]
ogg_c_args = []
if vorbis_dep.found()
    ogg_c_args += ['-DHAVE_LIBVORBIS']
    ogg_deps += vorbis_dep
endif
if ogg_dep.found()
    vlc_modules += {
        'name' : 'ogg',
        'sources' : files('ogg.c', 'oggseek.c', 'ogg_granule.c'),
        'link_with' : [xiph_meta_lib],
        'dependencies' : ogg_deps,
        'c_args' : ogg_c_args,
        'plugin_dir' : 'demux',
    }
endif

if (get_option('tests').allowed())
    # Xiph test
    xiph_test = executable('xiph_test',
        files('xiph_test.c'),
        include_directories: [vlc_include_dirs])

    test('xiph_test', xiph_test, suite: 'demux')
endif

# Demux dump
vlc_modules += {
    'name' : 'demuxdump',
    'sources' : files('demuxdump.c'),
    'plugin_dir' : 'demux',
}

# Raw DV demux
vlc_modules += {
    'name' : 'rawdv',
    'sources' : files('rawdv.c'),
    'plugin_dir' : 'demux',
}

# Raw Vid demux
vlc_modules += {
    'name' : 'rawvid',
    'sources' : files('rawvid.c'),
    'plugin_dir' : 'demux',
}

# au demux
vlc_modules += {
    'name' : 'au',
    'sources' : files('au.c'),
    'plugin_dir' : 'demux',
}

# Raw AUD demux
vlc_modules += {
    'name' : 'rawaud',
    'sources' : files('rawaud.c'),
    'plugin_dir' : 'demux',
}

# WAV demux module
vlc_modules += {
    'name' : 'wav',
    'sources' : files('wav.c'),
    'plugin_dir' : 'demux',
}

# NSV demux
vlc_modules += {
    'name' : 'nsv',
    'sources' : files('nsv.c'),
    'plugin_dir' : 'demux',
}

# HX raw video/audio IP camera demuxer
vlc_modules += {
    'name' : 'hx',
    'sources' : files('hx.c'),
    'plugin_dir' : 'demux',
}

# G64 RTP dumps demuxer
vlc_modules += {
    'name' : 'g64rtp',
    'sources' : files('g64rtp.c'),
    'plugin_dir' : 'demux',
}

# MPEG PS demux
vlc_modules += {
    'name' : 'ps',
    'sources' : files('mpeg/ps.c'),
    'plugin_dir' : 'demux',
}

vlc_modules += {
    'name' : 'psmf',
    'sources' : files('psmf.c'),
    'plugin_dir' : 'demux',
}

# libmodplug
libmodplug_dep = dependency('libmodplug', version: ['>= 0.8.4', '!= 0.8.8'],
    required: get_option('libmodplug'))
if libmodplug_dep.found()
    vlc_modules += {
        'name' : 'mod',
        'sources' : files('mod.c'),
        'dependencies' : [libmodplug_dep],
        'plugin_dir' : 'demux',
    }
endif

# PVA demux
vlc_modules += {
    'name' : 'pva',
    'sources' : files('pva.c'),
    'plugin_dir' : 'demux',
}

# AIFF demux
vlc_modules += {
    'name' : 'aiff',
    'sources' : files('aiff.c'),
    'plugin_dir' : 'demux',
}

# MJPEG demux
vlc_modules += {
    'name' : 'mjpeg',
    'sources' : files('mjpeg.c'),
    'plugin_dir' : 'demux',
}

# Subtitle demux
vlc_modules += {
    'name' : 'subtitle',
    'sources' : files('subtitle.c'),
    'dependencies' : [m_lib],
    'plugin_dir' : 'demux',
}

# ty demux
vlc_modules += {
    'name' : 'ty',
    'sources' : files('ty.c'),
    'plugin_dir' : 'demux',
}

# vobsub demux
vlc_modules += {
    'name' : 'vobsub',
    'sources' : files('vobsub.c'),
    'plugin_dir' : 'demux',
}

# voc demux
vlc_modules += {
    'name' : 'voc',
    'sources' : files('voc.c'),
    'plugin_dir' : 'demux',
}

# xa demux
vlc_modules += {
    'name' : 'xa',
    'sources' : files('xa.c'),
    'plugin_dir' : 'demux',
}

# nuv demux
vlc_modules += {
    'name' : 'nuv',
    'sources' : files('nuv.c'),
    'plugin_dir' : 'demux',
}

# tta demux
vlc_modules += {
    'name' : 'tta',
    'sources' : files('tta.c'),
    'plugin_dir' : 'demux',
}

# VC1 demux
vlc_modules += {
    'name' : 'vc1',
    'sources' : files('vc1.c'),
    'plugin_dir' : 'demux',
}

# CDG demux
vlc_modules += {
    'name' : 'demux_cdg',
    'sources' : files('cdg.c'),
    'plugin_dir' : 'demux',
}

# SMF demux
vlc_modules += {
    'name' : 'smf',
    'sources' : files('smf.c'),
    'plugin_dir' : 'demux',
}

# DMX Audio Music demux
vlc_modules += {
    'name' : 'dmxmus',
    'sources' : files('dmxmus.c'),
    'plugin_dir' : 'demux',
}

# Image demux
vlc_modules += {
    'name' : 'image',
    'sources' : files('image.c'),
    'plugin_dir' : 'demux',
}

# STL demux
vlc_modules += {
    'name' : 'demux_stl',
    'sources' : files('stl.c'),
    'plugin_dir' : 'demux',
}

# ASF demux
vlc_modules += {
    'name' : 'asf',
    'sources' : files('asf/asf.c', 'asf/libasf.c', 'asf/asfpacket.c'),
    'plugin_dir' : 'demux',
}

# AVI demux
vlc_modules += {
    'name' : 'avi',
    'sources' : files('avi/avi.c', 'avi/libavi.c'),
    'plugin_dir' : 'demux',
}

# CAF demux
vlc_modules += {
    'name' : 'caf',
    'sources' : files('caf.c'),
    'dependencies' : [m_lib],
    'plugin_dir' : 'demux',
}

# FFmpeg AVFormat demuxer
if avformat_dep.found()
    avformat_extra_sources = []
    if get_option('stream_outputs')
        avformat_extra_sources += 'avformat/mux.c'
    endif

    vlc_modules += {
        'name' : 'avformat',
        'sources' : files(
            'avformat/demux.c',
            'avformat/avformat.c',
            avformat_extra_sources
        ),
        'dependencies' : [avformat_dep, avutil_dep, avcodec_dep],
        'link_with' : [libavcodec_common],
        'link_args' : symbolic_linkargs,
        'plugin_dir' : 'demux',
        'enabled' : not get_option('merge-ffmpeg'),
    }
endif

# Directory demuxer
vlc_modules += {
    'name' : 'directory_demux',
    'sources' : files('directory.c'),
    'plugin_dir' : 'demux',
}

# ES demux
vlc_modules += {
    'name' : 'es',
    'sources' : files('mpeg/es.c', '../packetizer/dts_header.c'),
    'plugin_dir' : 'demux',
}

# h.26x demux
vlc_modules += {
    'name' : 'h26x',
    'sources' : files('mpeg/h26x.c', '../packetizer/h264_nal.c'),
    'plugin_dir' : 'demux',
}

# MKV demux
libebml_dep = dependency('libebml', 'EBML', required: get_option('matroska'))
libmatroska_dep = dependency('libmatroska', 'Matroska', required: get_option('matroska'))
if libebml_dep.found() and libmatroska_dep.found()
    vlc_modules += {
        'name' : 'mkv',
        'sources' : files(
            'mkv/mkv.cpp',
            'mkv/util.cpp',
            'mkv/virtual_segment.cpp',
            'mkv/matroska_segment.cpp',
            'mkv/matroska_segment_parse.cpp',
            'mkv/matroska_segment_seeker.cpp',
            'mkv/demux.cpp',
            'mkv/events.cpp',
            'mkv/Ebml_parser.cpp',
            'mkv/chapters.cpp',
            'mkv/chapter_command.cpp',
            'mkv/chapter_command_dvd.cpp',
            'mkv/chapter_command_script.cpp',
            'mkv/chapter_command_script_common.cpp',
            'mkv/stream_io_callback.cpp',
            'mkv/lzokay.cpp',
            'mkv/vlc_colors.c',
            'mp4/libmp4.c',
            '../packetizer/dts_header.c',
        ),
        'dependencies' : [libebml_dep, libmatroska_dep, z_dep],
        'plugin_dir' : 'demux',
    }
endif

# MP4 demux
vlc_modules += {
    'name' : 'mp4',
    'sources' : files(
        'mp4/mp4.c',
        'mp4/fragments.c',
        'mp4/libmp4.c',
        'mp4/heif.c',
        'mp4/essetup.c',
        'mp4/meta.c',
        'asf/asfpacket.c',
        'mp4/attachments.c',
    ),
    'dependencies' : [m_lib, z_dep],
    'plugin_dir' : 'demux',
}

# mock demux
vlc_modules += {
    'name' : 'demux_mock',
    'sources' : files('mock.c'),
    'install' : false,
}

# mpgv demux
vlc_modules += {
    'name' : 'mpgv',
    'sources' : files('mpeg/mpgv.c'),
    'plugin_dir' : 'demux',
}

# Playlist demux
vlc_modules += {
    'name' : 'playlist',
    'sources' : files(
        'playlist/asx.c',
        'playlist/b4s.c',
        'playlist/bdmv.c',
        'playlist/dvb.c',
        'playlist/ifo.c',
        'playlist/itml.c',
        'playlist/m3u.c',
        'playlist/pls.c',
        'playlist/podcast.c',
        'playlist/qtl.c',
        'playlist/ram.c',
        'playlist/sgimb.c',
        'playlist/wpl.c',
        'playlist/wms.c',
        'playlist/xspf.c',
        'playlist/playlist.c'),
    'plugin_dir' : 'demux',
}

# TS demux
aribb24_dep = dependency('aribb24', version: '>= 1.0.1', required: get_option('aribb24'))

# libdvbcsa 1.1.0 does not install a pkg-config file: look for the library too
dvbcsa_opt = get_option('dvbcsa')
libdvbcsa_dep = dependency('dvbcsa', required: dvbcsa_opt.enabled() ? false : dvbcsa_opt)
if not libdvbcsa_dep.found()
    libdvbcsa_dep = cc.find_library('dvbcsa', has_headers: 'dvbcsa/dvbcsa.h',
                                    required: dvbcsa_opt)
endif
if libdvbcsa_dep.found()
    if cc.has_function('dvbcsa_decrypt', dependencies: [libdvbcsa_dep]) and \
       cc.check_header('dvbcsa/dvbcsa.h', dependencies: [libdvbcsa_dep])
        libdvbcsa_dep = declare_dependency(
            dependencies: libdvbcsa_dep,
            compile_args: '-DHAVE_DVBCSA',
        )
    endif
endif

if libdvbpsi_dep.found()
    arrib24_define = []
    if aribb24_dep.found()
        arrib24_define += '-DHAVE_ARIBB24=1'
    endif

    vlc_modules += {
        'name' : 'ts',
        'sources' : files(
            'mpeg/ts.c',
            'mpeg/ts_pes.c',
            'mpeg/ts_pid.c',
            'mpeg/ts_psi.c',
            'mpeg/ts_si.c',
            'mpeg/ts_psip.c',
            'mpeg/ts_psip_dvbpsi_fixes.c',
            'mpeg/ts_decoders.c',
            'mpeg/ts_streams.c',
            'mpeg/ts_scte.c',
            'mpeg/sections.c',
            'mpeg/mpeg4_iod.c',
            'mpeg/ts_arib.c',
            'mpeg/ts_sl.c',
            'mpeg/ts_metadata.c',
            'mpeg/ts_hotfixes.c',
            '../mux/mpeg/csa.c',
            '../mux/mpeg/tables.c',
            '../mux/mpeg/tsutil.c',
            '../codec/atsc_a65.c',
            '../codec/opus_header.c',
        ),
        'dependencies' : [libdvbpsi_dep, aribb24_dep, libdvbcsa_dep],
        'c_args' : arrib24_define,
        'plugin_dir' : 'demux',
    }
endif

# GME
gme_dep = dependency('libgme', required: get_option('gme'))
vlc_modules += {
    'name' : 'gme',
    'sources' : files('gme.c'),
    'dependencies' : [gme_dep],
    'plugin_dir' : 'demux',
    'enabled': gme_dep.found(),
}

# sid
sid_dep = dependency('libsidplay2', required: get_option('sid'))
if cpp.check_header('sidplay/builders/resid.h', dependencies: sid_dep)
resid_dep = cpp.find_library('resid-builder', dirs: contrib_libdir, required: get_option('sid'))
vlc_modules += {
    'name' : 'sid',
    'sources' : files('sid.cpp'),
    'dependencies' : [sid_dep, resid_dep],
    'plugin_dir' : 'demux',
    'enabled': sid_dep.found() and resid_dep.found()
}
endif


# Adaptive streams demuxer

if get_option('adaptive').allowed()
    adaptive_includes = include_directories('adaptive', '.', '..')
    adaptive_lib = static_library('vlc_adaptive',
        # DASH specific sources
        'dash/mpd/AdaptationSet.cpp',
        'dash/mpd/AdaptationSet.h',
        'dash/mpd/DASHCommonAttributesElements.cpp',
        'dash/mpd/DASHCommonAttributesElements.h',
        'dash/mpd/DASHSegment.cpp',
        'dash/mpd/DASHSegment.h',
        'dash/mpd/ContentDescription.cpp',
        'dash/mpd/ContentDescription.h',
        'dash/mpd/IsoffMainParser.cpp',
        'dash/mpd/IsoffMainParser.h',
        'dash/mpd/MPD.cpp',
        'dash/mpd/MPD.h',
        'dash/mpd/Profile.cpp',
        'dash/mpd/Profile.hpp',
        'dash/mpd/ProgramInformation.cpp',
        'dash/mpd/ProgramInformation.h',
        'dash/mpd/Representation.cpp',
        'dash/mpd/Representation.h',
        'dash/mpd/TemplatedUri.cpp',
        'dash/mpd/TemplatedUri.hpp',
        'dash/mp4/IndexReader.cpp',
        'dash/mp4/IndexReader.hpp',
        'dash/DASHManager.cpp',
        'dash/DASHManager.h',
        'dash/DASHStream.cpp',
        'dash/DASHStream.hpp',

        # HLS specific sources
        'hls/playlist/M3U8.hpp',
        'hls/playlist/M3U8.cpp',
        'hls/playlist/Parser.hpp',
        'hls/playlist/Parser.cpp',
        'hls/playlist/HLSRepresentation.hpp',
        'hls/playlist/HLSRepresentation.cpp',
        'hls/playlist/HLSSegment.hpp',
        'hls/playlist/HLSSegment.cpp',
        'hls/playlist/Tags.hpp',
        'hls/playlist/Tags.cpp',
        'hls/HLSManager.hpp',
        'hls/HLSManager.cpp',
        'hls/HLSStreams.hpp',
        'hls/HLSStreams.cpp',
        'mpeg/timestamps.h',

        '../meta_engine/ID3Meta.h',

        # Smooth specific sources
        'smooth/mp4/SmoothIndexReader.cpp',
        'smooth/mp4/SmoothIndexReader.hpp',
        'smooth/playlist/CodecParameters.cpp',
        'smooth/playlist/CodecParameters.hpp',
        'smooth/playlist/ForgedInitSegment.hpp',
        'smooth/playlist/ForgedInitSegment.cpp',
        'smooth/playlist/Manifest.hpp',
        'smooth/playlist/Manifest.cpp',
        'smooth/playlist/MemoryChunk.hpp',
        'smooth/playlist/MemoryChunk.cpp',
        'smooth/playlist/SmoothParser.hpp',
        'smooth/playlist/SmoothParser.cpp',
        'smooth/playlist/QualityLevel.cpp',
        'smooth/playlist/QualityLevel.hpp',
        'smooth/playlist/SmoothSegment.hpp',
        'smooth/playlist/SmoothSegment.cpp',
        'smooth/SmoothManager.hpp',
        'smooth/SmoothManager.cpp',
        'smooth/SmoothStream.hpp',
        'smooth/SmoothStream.cpp',

        '../mux/mp4/libmp4mux.c',
        '../mux/mp4/libmp4mux.h',
        '../packetizer/h264_nal.c',
        '../packetizer/hevc_nal.c',
        '../packetizer/h266_nal.c',

        # General adaptive sources
        'adaptive/playlist/BaseAdaptationSet.cpp',
        'adaptive/playlist/BaseAdaptationSet.h',
        'adaptive/playlist/BasePeriod.cpp',
        'adaptive/playlist/BasePeriod.h',
        'adaptive/playlist/BasePlaylist.cpp',
        'adaptive/playlist/BasePlaylist.hpp',
        'adaptive/playlist/BaseRepresentation.cpp',
        'adaptive/playlist/BaseRepresentation.h',
        'adaptive/playlist/CodecDescription.cpp',
        'adaptive/playlist/CodecDescription.hpp',
        'adaptive/playlist/CommonAttributesElements.cpp',
        'adaptive/playlist/CommonAttributesElements.h',
        'adaptive/playlist/ICanonicalUrl.hpp',
        'adaptive/playlist/Inheritables.hpp',
        'adaptive/playlist/Inheritables.cpp',
        'adaptive/playlist/Role.hpp',
        'adaptive/playlist/Role.cpp',
        'adaptive/playlist/Segment.cpp',
        'adaptive/playlist/Segment.h',
        'adaptive/playlist/SegmentBase.cpp',
        'adaptive/playlist/SegmentBase.h',
        'adaptive/playlist/SegmentBaseType.cpp',
        'adaptive/playlist/SegmentBaseType.hpp',
        'adaptive/playlist/SegmentChunk.cpp',
        'adaptive/playlist/SegmentChunk.hpp',
        'adaptive/playlist/SegmentList.cpp',
        'adaptive/playlist/SegmentList.h',
        'adaptive/playlist/SegmentTimeline.cpp',
        'adaptive/playlist/SegmentTimeline.h',
        'adaptive/playlist/SegmentInformation.cpp',
        'adaptive/playlist/SegmentInformation.hpp',
        'adaptive/playlist/SegmentTemplate.cpp',
        'adaptive/playlist/SegmentTemplate.h',
        'adaptive/playlist/Url.cpp',
        'adaptive/playlist/Url.hpp',
        'adaptive/playlist/Templates.hpp',
        'adaptive/encryption/CommonEncryption.cpp',
        'adaptive/encryption/CommonEncryption.hpp',
        'adaptive/encryption/Keyring.cpp',
        'adaptive/encryption/Keyring.hpp',
        'adaptive/logic/AbstractAdaptationLogic.cpp',
        'adaptive/logic/AbstractAdaptationLogic.h',
        'adaptive/logic/AlwaysBestAdaptationLogic.cpp',
        'adaptive/logic/AlwaysBestAdaptationLogic.h',
        'adaptive/logic/AlwaysLowestAdaptationLogic.cpp',
        'adaptive/logic/AlwaysLowestAdaptationLogic.hpp',
        'adaptive/logic/BufferingLogic.cpp',
        'adaptive/logic/BufferingLogic.hpp',
        'adaptive/logic/IDownloadRateObserver.h',
        'adaptive/logic/NearOptimalAdaptationLogic.cpp',
        'adaptive/logic/NearOptimalAdaptationLogic.hpp',
        'adaptive/logic/PredictiveAdaptationLogic.hpp',
        'adaptive/logic/PredictiveAdaptationLogic.cpp',
        'adaptive/logic/RateBasedAdaptationLogic.h',
        'adaptive/logic/RateBasedAdaptationLogic.cpp',
        'adaptive/logic/Representationselectors.hpp',
        'adaptive/logic/Representationselectors.cpp',
        'adaptive/logic/RoundRobinLogic.cpp',
        'adaptive/logic/RoundRobinLogic.hpp',
        'adaptive/mp4/AtomsReader.cpp',
        'adaptive/mp4/AtomsReader.hpp',
        'adaptive/http/AuthStorage.cpp',
        'adaptive/http/AuthStorage.hpp',
        'adaptive/http/BytesRange.cpp',
        'adaptive/http/BytesRange.hpp',
        'adaptive/http/Chunk.cpp',
        'adaptive/http/Chunk.h',
        'adaptive/http/ConnectionParams.cpp',
        'adaptive/http/ConnectionParams.hpp',
        'adaptive/http/Downloader.cpp',
        'adaptive/http/Downloader.hpp',
        'adaptive/http/HTTPConnection.cpp',
        'adaptive/http/HTTPConnection.hpp',
        'adaptive/http/HTTPConnectionManager.cpp',
        'adaptive/http/HTTPConnectionManager.h',
        'adaptive/plumbing/CommandsQueue.cpp',
        'adaptive/plumbing/CommandsQueue.hpp',
        'adaptive/plumbing/Demuxer.cpp',
        'adaptive/plumbing/Demuxer.hpp',
        'adaptive/plumbing/FakeESOut.cpp',
        'adaptive/plumbing/FakeESOut.hpp',
        'adaptive/plumbing/FakeESOutID.cpp',
        'adaptive/plumbing/FakeESOutID.hpp',
        'adaptive/plumbing/SourceStream.cpp',
        'adaptive/plumbing/SourceStream.hpp',
        'adaptive/BlockStreamInterface.hpp',
        'adaptive/ID.hpp',
        'adaptive/ID.cpp',
        'adaptive/PlaylistManager.cpp',
        'adaptive/PlaylistManager.h',
        'adaptive/SegmentTracker.cpp',
        'adaptive/SegmentTracker.hpp',
        'adaptive/SharedResources.cpp',
        'adaptive/SharedResources.hpp',
        'adaptive/StreamFormat.cpp',
        'adaptive/StreamFormat.hpp',
        'adaptive/Streams.cpp',
        'adaptive/Streams.hpp',
        'adaptive/Time.hpp',
        'adaptive/tools/Conversions.hpp',
        'adaptive/tools/Conversions.cpp',
        'adaptive/tools/Debug.hpp',
        'adaptive/tools/FormatNamespace.cpp',
        'adaptive/tools/FormatNamespace.hpp',
        'adaptive/tools/Helper.cpp',
        'adaptive/tools/Helper.h',
        'adaptive/tools/Macros.hpp',
        'adaptive/tools/MovingAverage.hpp',
        'adaptive/tools/Properties.hpp',
        'adaptive/tools/Retrieve.cpp',
        'adaptive/tools/Retrieve.hpp',
        'adaptive/xml/DOMHelper.cpp',
        'adaptive/xml/DOMHelper.h',
        'adaptive/xml/DOMParser.cpp',
        'adaptive/xml/DOMParser.h',
        'adaptive/xml/Namespaces.cpp',
        'adaptive/xml/Namespaces.hpp',
        'adaptive/xml/Node.cpp',
        'adaptive/xml/Node.h',

        'mp4/libmp4.c',
        'mp4/libmp4.h',
        '../meta_engine/ID3Tag.h',
        include_directories: [vlc_include_dirs, adaptive_includes],
        dependencies: [libvlccore_dep, socket_libs, m_lib, z_dep, gcrypt_dep],
        link_with: vlc_http_lib,
        pic: true,
        build_by_default: false,
        install: false,
    )

    vlc_modules += {
        'name' : 'adaptive',
        'sources' : files('adaptive/adaptive.cpp'),
        'include_directories' : adaptive_includes,
        'link_with' : adaptive_lib,
        'plugin_dir' : 'demux',
    }

    vlc_tests += {
        'name' : 'adaptive_test',
        'suite' : 'demux',
        'sources' : files(
            'adaptive/test/logic/BufferingLogic.cpp',
            'adaptive/test/tools/Conversions.cpp',
            'adaptive/test/playlist/Inheritables.cpp',
            'adaptive/test/playlist/M3U8.cpp',
            'adaptive/test/playlist/SegmentBase.cpp',
            'adaptive/test/playlist/SegmentList.cpp',
            'adaptive/test/playlist/SegmentTemplate.cpp',
            'adaptive/test/playlist/SegmentTimeline.cpp',
            'adaptive/test/playlist/TemplatedUri.cpp',
            'adaptive/test/plumbing/CommandsQueue.cpp',
            'adaptive/test/plumbing/FakeEsOut.cpp',
            'adaptive/test/SegmentTracker.cpp',
            'adaptive/test/test.cpp',
            'adaptive/test/test.hpp',
        ),
        'include_directories' : adaptive_includes,
        'link_with' : adaptive_lib,
        'module_depends' : ['adaptive'],
    }
endif

vlc_modules += {
    'name' : 'ytdl',
    'sources' : files('ytdl.c'),
    'c_args' : host_system == 'windows' ? '-DEXEEXT=".exe"' : '-DEXEEXT=""',
    'link_with' : vlc_json_lib,
    'plugin_dir' : 'demux',
    'enabled' : host_system not in ['android', 'emscripten']
}

# noseek demux
vlc_modules += {
    'name' : 'noseek',
    'sources' : files('filter/noseek.c'),
    'plugin_dir' : 'demux',
}
