/*****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
 *
 * Author: Prince Gupta <guptaprince8832@gmail.com>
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
import QtQml.Models

import VLC.MainInterface
import VLC.Widgets as Widgets
import VLC.Util
import VLC.Style

Loader {
    id: root

    /*
      A component for loading view subtypes depending on model or user preferences.
      It also handles common actions across sub views such as -
      restoring of initialIndex when view is reloaded and navigation cancel.

      Following are required inputs -
    */

    // components to load depending on MainCtx.gridView
    required property Component grid
    required property Component list

    // component to load when provided model is empty
    required property Component emptyLabel

    // view's model
    required property BaseModel model

    // behave like a Page
    property var pagePrefix: []

    // default `loadingComponent` which is instantiated as `_loadingItem`
    // only once, i.e., when the model is loading for the first time
    property Component loadingComponent: Component {
        Widgets.ProgressIndicator {
            text: ""
        }
    }

    property Item _loadingItem: null

    readonly property bool isLoading: model.loading

    property real leftPadding
    property real rightPadding

    onIsLoadingChanged: {
        // Adjust the cursor. Unless the loaded item (view) sets a cursor
        // globally or for itself, this is going to be respected. It should
        // be noted that cursor adjustment is conventionally not delayed,
        // unlike indicators:
        if (isLoading) {
            MainCtx.setCursor(root, Qt.BusyCursor)
        } else {
            MainCtx.unsetCursor(root)
        }

        if (isLoading && !_loadingItem && loadingComponent)
            _loadingItem = loadingComponent.createObject(this, {
                "anchors.centerIn": root,
                "visible": false,
                "z": 1
            })
        else if (!isLoading && _loadingItem) _loadingItem.visible = false
    }

    readonly property int count: model.count

    readonly property bool hasGridListMode: !!grid && !!list

    property bool isSearchable: false

    property var sortModel: []

    property ItemSelectionModel selectionModel: ListSelectionModel {
        model: root.model
    }

    Theme.colorSet: Theme.View

    // the index to "go to" when the view is loaded
    property int initialIndex: -1

    property int _lastFocusReason: Qt.OtherFocusReason

    // used in custom focus management for explicit "focusReason" transfer
    function setCurrentItemFocus(reason) {
        if (reason !== undefined)
            _lastFocusReason = reason

        const emptyItem = emptyLabelLoader.item
        if (emptyItem) {
            if (typeof emptyItem.setCurrentItemFocus === "function")
                emptyItem.setCurrentItemFocus(_lastFocusReason)
            else
                Helpers.enforceFocus(emptyItem, _lastFocusReason)
        } else {
            setCurrentItemFocusDefault(_lastFocusReason)
        }
    }

    // NOTE: We have to use a Component here. When using a var the onCurrentComponentChanged event
    //       gets called multiple times even when the currentComponent stays the same.
    property Component currentComponent: MainCtx.gridView ? grid : list

    // ### StackView compat:
    property alias initialItem: root.sourceComponent
    property alias currentItem: root.item

    readonly property var itemAtIndex: currentItem?.itemAtIndex

    // Navigation

    // handle cancelAction, if currentIndex is set reset it to 0
    // otherwise perform default Navigation action
    Navigation.cancelAction: function () {
        if (isLoading || count === 0 || currentItem === null || currentItem.currentIndex === 0)
            return false // transfer cancel action to parent

        if (currentItem.hasOwnProperty("positionViewAtIndex"))
            currentItem.positionViewAtIndex(0, ItemView.Contain)

        currentItem.setCurrentItem(0)

        return true
    }

    // Events

    Component.onCompleted: {
        _updateView()

        // NOTE: This call is useful to avoid a binding loop on currentComponent.
        currentComponentChanged.connect(_updateView)

        isLoadingChanged() // in case boolean default value is `true`, currently it is not
    }

    onModelChanged: resetFocus()

    onInitialIndexChanged: resetFocus()

    onLoaded: {
        // Padding is supposed to be the margins of the content,
        // propagating padding is not conventional. But we have
        // to do this because that is what `PageLoader` through
        // `StackViewExt` does.

        if (item.leftPadding !== undefined) {
            item.leftPadding = Qt.binding(function() {
                return root.leftPadding
            })
        }

        if (item.rightPadding !== undefined) {
            item.rightPadding = Qt.binding(function() {
                return root.rightPadding
            })
        }
    }

    Connections {
        target: model

        function onCountChanged() {
            if (selectionModel.hasSelection)
                return

            resetFocus()
        }
    }

    // makes the views currentIndex initial index and position view at that index
    function resetFocus() {
        if (isLoading || count === 0 || initialIndex === -1) return

        var index

        if (initialIndex < count)
            index = initialIndex
        else
            index = 0

        selectionModel.select(model.index(index, 0), ItemSelectionModel.ClearAndSelect)

        if (currentItem.hasOwnProperty("positionViewAtIndex"))
            currentItem.positionViewAtIndex(index, ItemView.Contain)

        currentItem.setCurrentItem(index)
    }

    function setCurrentItemFocusDefault(reason) {
        if (currentItem) {
            if (currentItem.setCurrentItemFocus)
                currentItem.setCurrentItemFocus(reason)
            else
                currentItem.forceActiveFocus(reason)
        } else
            Helpers.enforceFocus(root, reason)
    }

    function positionContentAtBeginning() {
        if (currentItem?.positionViewAtBeginningAnimated)
            currentItem.positionViewAtBeginningAnimated()
        else if (currentItem?.positionViewAtBeginning)
            currentItem.positionViewAtBeginning()
    }

    function _updateView() {
        if (currentItem && currentItem.activeFocus)
            _loadView(currentItem.focusReason ?? _lastFocusReason)
        else if (activeFocus)
            _loadView(_lastFocusReason)
        else
            _loadView()
    }

    function _loadView(reason) {
        sourceComponent = currentComponent

        if (typeof reason !== "undefined")
            setCurrentItemFocus(reason)
    }

    Timer {
        running: isLoading && _loadingItem

        interval: VLCStyle.duration_humanMoment

        onTriggered: {
            _loadingItem.visible = true
        }
    }

    Loader {
        id: emptyLabelLoader

        anchors.centerIn: parent

        z: 1

        // We can not depend on the existence of loading indicator here, unless we want this to be a delayed binding.
        // Instead, use the condition where loading indicator is created (either shown, or pending to be shown):
        active: (root.count === 0) && root.emptyLabel && (!root.isLoading || !root.loadingComponent)

        sourceComponent: emptyLabel

        onLoaded: {
            item.focus = true
            if (root.activeFocus)
                root.setCurrentItemFocus()
        }
    }

    Binding {
        target: emptyLabelLoader.item as Widgets.EmptyLabel
        property: "heightLimit"
        value: root.height
    }

    // Keep focus in the visible view when the loader is focused.
    Binding {
        target: emptyLabelLoader.item ? emptyLabelLoader : root.currentItem
        when: root.activeFocus
        property: "focus"
        value: true
    }
}
