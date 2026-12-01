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
#ifndef VLC_COLOR_CONTEXT_H
#define VLC_COLOR_CONTEXT_H

#include <QObject>
#include <QColor>
#include <QtQml/qqmlregistration.h>
#include <QtQuickControls2/QQuickAttachedPropertyPropagator>

#include "qtthemeprovider.hpp"

Q_MOC_INCLUDE("style/systempalette.hpp")

class SystemPalette;
class QQuickWindow;
class Theme;

class ColorProperty {
    Q_GADGET
    QML_VALUE_TYPE(colorProperty)

    Q_PROPERTY(QColor primary READ primary CONSTANT FINAL)
    Q_PROPERTY(QColor secondary READ secondary CONSTANT FINAL)
    Q_PROPERTY(QColor highlight READ highlight CONSTANT FINAL)
    Q_PROPERTY(QColor link READ link CONSTANT FINAL)

    Q_PROPERTY(QColor positive READ positive CONSTANT FINAL)
    Q_PROPERTY(QColor neutral READ neutral CONSTANT FINAL)
    Q_PROPERTY(QColor negative READ negative CONSTANT FINAL)

public:
    ColorProperty() = default;
    ColorProperty(const Theme* context, int section);

    QColor primary() const;
    QColor secondary() const;
    QColor highlight() const;
    QColor link() const;
    QColor positive() const;
    QColor neutral() const;
    QColor negative() const;

private:
    const Theme* m_context;
    int m_section;
};

Q_DECLARE_METATYPE(ColorProperty)

/**
 * Theme is exposed to QML as the Theme attached property:
 *
 * \code
 * Item {
 *     Theme.colorSet: Theme.ToolButton
 *     Theme.hovered: hoverHandler.hovered
 *
 *     Rectangle { color: parent.Theme.bg.primary }
 * }
 * \endcode
 *
 * The palette, the color set and the state are propagated to the attached
 * objects of the child items, popups and windows (see
 * QQuickAttachedPropertyPropagator) unless they are explicitly set,
 * resetting a property (assigning undefined) restores the inheritance.
 *
 * As with QQuickAttachedPropertyPropagator, popups inherit from the window they
 * are shown in and windows from their transient parent, not from the item that
 * declares them. A popup that needs the colors of the item that opens it
 * forwards them explicitly:
 *
 * \code
 * T.Popup {
 *     Theme.palette: control.Theme.palette
 * }
 * \endcode
 *
 * As with QQuickAttachedPropertyPropagator, a context looks for its parent
 * again when the item it is attached to changes parent or window, not when
 * one of its ancestors does. Subtrees built before being inserted in the
 * scene (loaders, delegates, ...) are fine as they change window, but an item
 * moved at runtime within the same window needs its own Theme for the
 * contexts below it to follow.
 */
class Theme : public QQuickAttachedPropertyPropagator {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Theme is only available as an attached property")
    QML_ATTACHED(Theme)

public:
    enum ColorSet {
        View  = VQTC_SET_VIEW ,
        Window = VQTC_SET_WINDOW,
        Item = VQTC_SET_ITEM,
        Badge = VQTC_SET_BADGE,
        ButtonStandard = VQTC_SET_BUTTON_STANDARD,
        ButtonAccent= VQTC_SET_BUTTON_ACCENT,
        ToolButton = VQTC_SET_TOOL_BUTTON,
        TabButton = VQTC_SET_TAB_BUTTON,
        MenuBar = VQTC_SET_MENUBAR,
        Tooltip = VQTC_SET_TOOLTIP,
        Slider = VQTC_SET_SLIDER,
        ComboBox = VQTC_SET_COMBOBOX,
        SpinBox = VQTC_SET_SPINBOX,
        TextField = VQTC_SET_TEXTFIELD,
        Switch = VQTC_SET_SWITCH,
        ColorSetUndefined = -1
    };
    Q_ENUM(ColorSet)

    enum ColorState {
        Normal = VQTC_STATE_NORMAL,
        Disabled = VQTC_STATE_DISABLED,
        Pressed = VQTC_STATE_PRESSED,
        Hovered = VQTC_STATE_HOVERED,
        Focused =  VQTC_STATE_FOCUSED
    };

    enum ColorSection {
        Fg = VQTC_SECTION_FG,
        Bg = VQTC_SECTION_BG,
        Decoration = VQTC_SECTION_DECORATION
    };

    enum ColorName {
        Primary = VQTC_NAME_PRIMARY,
        Secondary = VQTC_NAME_SECONDARY,
        Highlight = VQTC_NAME_HIGHLIGHT,
        Link = VQTC_NAME_LINK,
        Positive = VQTC_NAME_POSITIVE,
        Neutral = VQTC_NAME_NEUTRAL,
        Negative = VQTC_NAME_NEGATIVE,

        //roles for decorations
        VisualFocus = VQTC_NAME_VISUAL_FOCUS,
        Border = VQTC_NAME_BORDER,
        Accent = VQTC_NAME_ACCENT,
        Shadow = VQTC_NAME_SHADOW,
        Separator = VQTC_NAME_SEPARATOR,
        Indicator = VQTC_NAME_INDICATOR
    };

    Q_PROPERTY(SystemPalette* palette READ palette WRITE setPalette RESET resetPalette NOTIFY paletteChanged FINAL)
    Q_PROPERTY(ColorSet colorSet READ colorSet WRITE setColorSet RESET resetColorSet NOTIFY colorSetChanged FINAL)

    // The state (enabled, hovered, focused, pressed) is inherited as a whole:
    // setting any of these properties makes the state of this context explicit,
    // the other state properties then take their default value.
    // Resetting any of them restores the inheritance of the whole state.

    // true by default, a context is disabled when its parent context is disabled
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled RESET resetState NOTIFY enabledChanged FINAL)
    // mouse hover
    Q_PROPERTY(bool hovered READ hovered WRITE setHovered RESET resetState NOTIFY hoveredChanged FINAL)
    // keyboard focused
    Q_PROPERTY(bool focused READ focused WRITE setFocused RESET resetState NOTIFY focusedChanged FINAL)
    // intermediate state when user presses, false by default
    Q_PROPERTY(bool pressed READ pressed WRITE setPressed RESET resetState NOTIFY pressedChanged FINAL)

    //exposed colors
    Q_PROPERTY(ColorProperty bg READ bg NOTIFY colorsChanged FINAL)
    Q_PROPERTY(ColorProperty fg READ fg NOTIFY colorsChanged FINAL)

    //decoration colors
    Q_PROPERTY(QColor visualFocus READ visualFocus NOTIFY colorsChanged FINAL)
    Q_PROPERTY(QColor border READ border NOTIFY colorsChanged FINAL)
    Q_PROPERTY(QColor separator READ separator NOTIFY colorsChanged FINAL)
    Q_PROPERTY(QColor indicator READ indicator NOTIFY colorsChanged FINAL)
    Q_PROPERTY(QColor shadow READ shadow NOTIFY colorsChanged FINAL)
    Q_PROPERTY(QColor accent READ accent NOTIFY colorsChanged FINAL)

    // true when a palette and a color set are available
    Q_PROPERTY(bool initialized READ initialized NOTIFY initializedChanged FINAL)

public:
    explicit Theme(QObject* parent = nullptr);

    static Theme* qmlAttachedProperties(QObject* object);

    QColor getColor(ColorSection section, ColorName color) const;

    SystemPalette* palette() const { return m_palette.value; }
    ColorSet colorSet() const { return m_colorSet.value; }
    bool enabled() const { return m_parentEnabled && m_state.value.enabled; }
    bool hovered() const { return m_state.value.hovered; }
    bool focused() const { return m_state.value.focused; }
    bool pressed() const { return m_state.value.pressed; }
    inline ColorProperty bg() const { return ColorProperty{ this, Bg }; }
    inline ColorProperty fg() const { return ColorProperty{ this, Fg }; }
    QColor visualFocus() const;
    QColor border() const;
    QColor separator() const;
    QColor indicator() const;
    QColor shadow() const;
    QColor accent() const;
    bool initialized() const { return m_initialized; }

    void setPalette(SystemPalette*);
    void resetPalette();
    void setColorSet(ColorSet);
    void resetColorSet();

    void setEnabled(bool);
    void setHovered(bool);
    void setFocused(bool);
    void setPressed(bool);
    void resetState();

signals:
    void colorsChanged();
    void paletteChanged();
    void colorSetChanged();
    void enabledChanged();
    void hoveredChanged();
    void focusedChanged();
    void pressedChanged();
    void initializedChanged();

protected:
    void attachedParentChange(QQuickAttachedPropertyPropagator* newParent,
                              QQuickAttachedPropertyPropagator* oldParent) override;

private:
    struct State {
        bool enabled = true;
        bool hovered = false;
        bool focused = false;
        bool pressed = false;
        bool operator==(const State& o) const {
            return enabled == o.enabled && hovered == o.hovered
                && focused == o.focused && pressed == o.pressed;
        }
    };

    template<typename T>
    struct Inheritable {
        T value;
        bool isExplicit = false;
    };

    enum class Origin { Explicit, Inherited };

    template<typename T>
    using Member = Inheritable<T> Theme::*;
    template<typename T>
    using ChangeHandler = void (Theme::*)(const T& oldValue);

    /// assign @a value to @a member, and propagate it to the child contexts
    /// that inherit it, @a onChanged is called on every context that changed
    template<typename T>
    void assign(Member<T> member, const T& value, Origin origin, ChangeHandler<T> onChanged);
    /// make @a member inherited again
    template<typename T>
    void reset(Member<T> member, const T& defaultValue, ChangeHandler<T> onChanged);

    Theme* parentContext() const;
    void inheritFrom(const Theme* parent);
    void setParentEnabled(bool);
    void setStateFlag(bool State::* flag, bool value);

    void onPaletteChanged(SystemPalette* const& oldPalette);
    void onColorSetChanged(const ColorSet& oldColorSet);
    void onStateChanged(const State& oldState);
    void updateInitialized();

    Inheritable<SystemPalette*> m_palette { nullptr };
    Inheritable<ColorSet> m_colorSet { ColorSetUndefined };
    Inheritable<State> m_state {};
    //whether the parent context is enabled, inherited even with an explicit state
    bool m_parentEnabled = true;
    bool m_initialized = false;
};

#endif // VLC_COLOR_CONTEXT_H
