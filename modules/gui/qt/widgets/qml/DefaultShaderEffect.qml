/*****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * ( at your option ) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/
import QtQuick

import VLC.MainInterface // Only for Qt version check
import VLC.Widgets as Widgets

Widgets.ShaderEffectExt {
    id: root

    // OpenGL ES specs forbid mixing versions, some implementations such as open source Nvidia are
    // lenient but some, such as Mesa, are not. We don't provide vertex shader at all times because
    // it breaks batching (unless our C++ backed `ShaderEffectExt` is available), but for the sake
    // of not breaking the component we can do this with old Qt versions where we don't strive for
    // performance. Qt 6.12.2 provides compatible vertex shader, so we only do this with old Qt:
    vertexShader: (MainCtx.qtVersion() < MainCtx.qtVersionCheck(6, 12, 2) &&
                   (GraphicsInfo.api === GraphicsInfo.OpenGL) &&
                   (GraphicsInfo.renderableType === GraphicsInfo.SurfaceFormatOpenGLES)) ? texturedPoint2DVertexShader
                                                                                         : ""

    readonly property url texturedPoint2DVertexShader: "qrc:///shaders/TexturedPoint2D.vert.qsb"

    requiresFullMatrix: (vertexShader !== texturedPoint2DVertexShader)
}
