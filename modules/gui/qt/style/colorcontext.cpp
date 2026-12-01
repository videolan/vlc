/*****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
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
#include "colorcontext.hpp"
#include "systempalette.hpp"

#include <QQuickItem>
#include <QQuickWindow>
#include <QtQml/qqml.h>

ColorProperty::ColorProperty(const Theme* context, int section)
    : m_context(context)
    , m_section(section)
{}

QColor ColorProperty::primary() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Primary);
}

QColor ColorProperty::secondary() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Secondary);
}

QColor ColorProperty::highlight() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Highlight);
}

QColor ColorProperty::link() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Link);
}

QColor ColorProperty::positive() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Positive);
}

QColor ColorProperty::neutral() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Neutral);
}

QColor ColorProperty::negative() const
{
    return m_context->getColor(
        static_cast<Theme::ColorSection>(m_section),
        Theme::Negative);
}


Theme::Theme(QObject* parent)
    : QQuickAttachedPropertyPropagator(parent)
{
    initialize();
}


Theme* Theme::qmlAttachedProperties(QObject* object)
{
    return new Theme(object);
}

Theme* Theme::parentContext() const
{
    return qobject_cast<Theme*>(attachedParent());
}

void Theme::attachedParentChange(QQuickAttachedPropertyPropagator*,
                                        QQuickAttachedPropertyPropagator*)
{
    inheritFrom(parentContext());
}

void Theme::inheritFrom(const Theme* parent)
{
    assign(&Theme::m_palette, parent ? parent->m_palette.value : nullptr,
           Origin::Inherited, &Theme::onPaletteChanged);
    assign(&Theme::m_colorSet, parent ? parent->m_colorSet.value : ColorSetUndefined,
           Origin::Inherited, &Theme::onColorSetChanged);
    assign(&Theme::m_state, parent ? parent->m_state.value : State{},
           Origin::Inherited, &Theme::onStateChanged);
    setParentEnabled(parent ? parent->enabled() : true);
}

template<typename T>
void Theme::assign(Member<T> member, const T& value, Origin origin, ChangeHandler<T> onChanged)
{
    Inheritable<T>& property = this->*member;
    if (origin == Origin::Explicit)
        property.isExplicit = true;
    else if (property.isExplicit)
        return;

    if (property.value == value)
        return;

    const T oldValue = property.value;
    property.value = value;
    (this->*onChanged)(oldValue);

    for (QQuickAttachedPropertyPropagator* child : attachedChildren())
    {
        if (auto childContext = qobject_cast<Theme*>(child))
            childContext->assign(member, value, Origin::Inherited, onChanged);
    }
}

template<typename T>
void Theme::reset(Member<T> member, const T& defaultValue, ChangeHandler<T> onChanged)
{
    Inheritable<T>& property = this->*member;
    if (!property.isExplicit)
        return;

    property.isExplicit = false;
    const Theme* parent = parentContext();
    assign(member, parent ? (parent->*member).value : defaultValue, Origin::Inherited, onChanged);
}

// palette

void Theme::setPalette(SystemPalette* palette)
{
    assign(&Theme::m_palette, palette, Origin::Explicit, &Theme::onPaletteChanged);
}

void Theme::resetPalette()
{
    reset<SystemPalette*>(&Theme::m_palette, nullptr, &Theme::onPaletteChanged);
}

void Theme::onPaletteChanged(SystemPalette* const& oldPalette)
{
    if (oldPalette)
        disconnect(oldPalette, nullptr, this, nullptr);

    if (SystemPalette* palette = m_palette.value)
    {
        connect(palette, &SystemPalette::sourceChanged, this, &Theme::colorsChanged);
        connect(palette, &SystemPalette::paletteChanged, this, &Theme::colorsChanged);
        //the context that sets the palette restores the inheritance, its
        //children follow
        connect(palette, &QObject::destroyed, this, [this]() {
            if (m_palette.isExplicit)
                resetPalette();
        });
    }

    updateInitialized();
    emit paletteChanged();
    emit colorsChanged();
}

// color set

void Theme::setColorSet(ColorSet colorSet)
{
    assign(&Theme::m_colorSet, colorSet, Origin::Explicit, &Theme::onColorSetChanged);
}

void Theme::resetColorSet()
{
    reset(&Theme::m_colorSet, ColorSetUndefined, &Theme::onColorSetChanged);
}

void Theme::onColorSetChanged(const ColorSet&)
{
    updateInitialized();
    emit colorSetChanged();
    emit colorsChanged();
}

void Theme::updateInitialized()
{
    const bool initialized = m_palette.value && m_colorSet.value != ColorSetUndefined;
    if (initialized == m_initialized)
        return;
    m_initialized = initialized;
    emit initializedChanged();
}

// state

void Theme::setStateFlag(bool State::* flag, bool value)
{
    //the first explicit assignment starts from a default state
    State state = m_state.isExplicit ? m_state.value : State{};
    state.*flag = value;
    assign(&Theme::m_state, state, Origin::Explicit, &Theme::onStateChanged);
}

void Theme::setEnabled(bool enabled) { setStateFlag(&State::enabled, enabled); }
void Theme::setHovered(bool hovered) { setStateFlag(&State::hovered, hovered); }
void Theme::setFocused(bool focused) { setStateFlag(&State::focused, focused); }
void Theme::setPressed(bool pressed) { setStateFlag(&State::pressed, pressed); }

void Theme::resetState()
{
    reset(&Theme::m_state, State{}, &Theme::onStateChanged);
}

void Theme::onStateChanged(const State& oldState)
{
    const State& state = m_state.value;
    if (oldState.hovered != state.hovered)
        emit hoveredChanged();
    if (oldState.focused != state.focused)
        emit focusedChanged();
    if (oldState.pressed != state.pressed)
        emit pressedChanged();

    const bool wasEnabled = m_parentEnabled && oldState.enabled;
    if (wasEnabled != enabled())
    {
        emit enabledChanged();
        //the enabled state is propagated to every child, even the ones with
        //an explicit state
        for (QQuickAttachedPropertyPropagator* child : attachedChildren())
        {
            if (auto childContext = qobject_cast<Theme*>(child))
                childContext->setParentEnabled(enabled());
        }
    }

    emit colorsChanged();
}

void Theme::setParentEnabled(bool parentEnabled)
{
    if (m_parentEnabled == parentEnabled)
        return;

    const bool wasEnabled = enabled();
    m_parentEnabled = parentEnabled;
    if (wasEnabled == enabled())
        return;

    emit enabledChanged();
    emit colorsChanged();
    for (QQuickAttachedPropertyPropagator* child : attachedChildren())
    {
        if (auto childContext = qobject_cast<Theme*>(child))
            childContext->setParentEnabled(enabled());
    }
}

// colors

QColor Theme::getColor(ColorSection section, ColorName color) const
{
    if (!m_palette.value)
        return Qt::magenta;

    ColorState state = Theme::Normal;
    if (!enabled())
        state = Theme::Disabled;
    else if (m_state.value.pressed)
        state = Theme::Pressed;
    else if (m_state.value.focused)
        state = Theme::Focused;
    else if (m_state.value.hovered)
        state = Theme::Hovered;

    return m_palette.value->getColor(m_colorSet.value, section, color, state);
}

QColor Theme::visualFocus() const
{
    return getColor(Decoration, VisualFocus);
}

QColor Theme::border() const
{
    return getColor(Decoration, Border);
}

QColor Theme::separator() const
{
    return getColor(Decoration, Separator);
}

QColor Theme::indicator() const
{
    return getColor(Decoration, Indicator);
}

QColor Theme::shadow() const
{
    return getColor(Decoration, Shadow);
}

QColor Theme::accent() const
{
    return getColor(Decoration, Accent);
}
