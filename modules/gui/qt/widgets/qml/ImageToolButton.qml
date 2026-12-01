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
import VLC.Widgets as Widgets

import VLC.Style

T.ToolButton {
    id: control

    property url imageSource: ""

    property string description

    property bool paintOnly: false

    property size sourceSize: Qt.size(VLCStyle.icon_normal, VLCStyle.icon_normal)

    flat: true

    padding: 0

    enabled: !paintOnly

    implicitWidth: control.sourceSize.width + leftPadding + rightPadding
    implicitHeight: control.sourceSize.height + topPadding + bottomPadding
    baselineOffset: contentItem.y + contentItem.baselineOffset

    Keys.priority: Keys.AfterItem
    Keys.onPressed: (event) => Navigation.defaultKeyAction(event)

    //Accessible
    Accessible.onPressAction: control.clicked()
    Accessible.name: description

    // Tooltip
    T.ToolTip.visible: (hovered || visualFocus)
    T.ToolTip.delay: VLCStyle.delayToolTipAppear
    T.ToolTip.text: description

    Theme.colorSet: Theme.ToolButton

    Theme.enabled: control.enabled || control.paintOnly
    Theme.focused: control.visualFocus
    Theme.hovered: control.hovered
    Theme.pressed: control.down

    background: AnimatedBackground {
        width: control.sourceSize.width
        height: control.sourceSize.height

        enabled: control.Theme.initialized

        color: (!control.flat || (control.enabled && (control.hovered || control.down)))
               ? control.Theme.bg.primary : Qt.alpha(control.Theme.bg.primary, 0.0)
        border.color: {
            if (control.visualFocus)
                return control.Theme.visualFocus
            if (!control.flat || (control.enabled && (control.hovered || control.down)))
                return control.Theme.border
            return Qt.alpha(control.Theme.border, 0.0)
        }
    }

    contentItem: Image {
        anchors.centerIn: control

        source: control.imageSource

        fillMode: Image.PreserveAspectFit

        width: control.sourceSize.width
        height: control.sourceSize.height
        sourceSize: control.sourceSize

    }

}
