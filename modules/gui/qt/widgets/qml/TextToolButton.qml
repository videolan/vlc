/*****************************************************************************
 * Copyright (C) 2019 VLC authors and VideoLAN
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
import QtQuick.Templates as T

import VLC.MainInterface
import VLC.Style

T.ToolButton {
    id: control

    // NOTE: May not be respected if font.underline is set explicitly
    property bool underlineOnHover: false

    flat: true

    font.pixelSize: VLCStyle.fontSize_normal
    font.underline: underlineOnHover && (hovered || down)

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                             implicitContentHeight + topPadding + bottomPadding)

    padding: VLCStyle.margin_xxsmall

    property real radius: VLCStyle.button_radius

    // Keys

    Keys.priority: Keys.AfterItem

    Keys.onPressed: (event) => Navigation.defaultKeyAction(event)

    // Accessible

    Accessible.onPressAction: control.clicked()

    Theme.colorSet: Theme.ToolButton

    Theme.enabled: control.enabled
    Theme.focused: control.visualFocus
    Theme.hovered: control.hovered
    Theme.pressed: control.down

    contentItem: T.Label {
        text: control.text
        font: control.font
        color: control.Theme.fg.primary
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter

        //button text is already exposed
        Accessible.ignored: true
    }

    background: AnimatedBackground {
        enabled: control.Theme.initialized
        color: (!control.font.underline && (!control.flat || (control.enabled && (control.hovered || control.down))))
               ? control.Theme.bg.primary : Qt.alpha(control.Theme.bg.primary, 0.0)
        border.color: {
            if (control.visualFocus)
                return control.Theme.visualFocus
            if (!control.font.underline && (!control.flat || (control.enabled && (control.hovered || control.down))))
                return control.Theme.border
            return Qt.alpha(control.Theme.border, 0.0)
        }
        radius: control.radius
    }
}
