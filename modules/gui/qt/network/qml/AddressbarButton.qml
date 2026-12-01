
/*****************************************************************************
 * Copyright (C) 2020 VLC authors and VideoLAN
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

import VLC.Style
import VLC.Widgets as Widgets
import VLC.Network
import VLC.Util

T.Button {
    id: button

    // Properties

    property color foregroundColor: Theme.fg.primary
    property color backgroundColor: Theme.bg.primary

    // Settings

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                             implicitContentHeight + topPadding + bottomPadding)

    baselineOffset: contentItem ? contentItem.y + contentItem.baselineOffset : 0

    padding: VLCStyle.margin_xxsmall

    font.pixelSize: (display === T.Button.IconOnly) ? VLCStyle.icon_normal
                                                    : VLCStyle.fontSize_large

    // Children

    Theme.colorSet: Theme.ButtonStandard

    Theme.enabled: button.enabled
    Theme.focused: button.visualFocus
    Theme.hovered: button.hovered || button.highlighted
    Theme.pressed: button.down

    background: Widgets.AnimatedBackground {
        enabled: button.Theme.initialized
        color: button.backgroundColor
        border.color: visualFocus ? button.Theme.visualFocus : Qt.alpha(button.Theme.visualFocus, 0.0)
    }

    contentItem: contentLoader.item

    Loader {
        id: contentLoader

        sourceComponent: (button.display === T.Button.IconOnly) ? iconTextContent
                                                                : textContent
    }

    Component {
        id: iconTextContent

        Widgets.IconLabel {
            verticalAlignment: Text.AlignVCenter

            text: button.text

            elide: Text.ElideRight

            color: button.foregroundColor

            font.pixelSize: button.font.pixelSize

            DelayedBehavior on color {
                delayedEnabled: button.Theme.initialized

                ColorAnimation {
                    duration: VLCStyle.duration_long
                }
            }
        }
    }

    Component {
        id: textContent

        Widgets.SubtitleLabel {
            verticalAlignment: Text.AlignVCenter

            text: button.text

            color: button.foregroundColor

            font.weight: (highlighted) ? Font.DemiBold : Font.Normal
        }
    }
}
