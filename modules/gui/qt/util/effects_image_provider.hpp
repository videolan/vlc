/*****************************************************************************
 * Copyright (C) 2022 VLC authors and VideoLAN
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

#ifndef EFFECTS_IMAGE_PROVIDER_HPP
#define EFFECTS_IMAGE_PROVIDER_HPP

#include <QObject>
#include <QUrl>
#include <QSize>
#include <QQuickImageProvider>
#include <QQmlEngine>

class EffectsImageProvider : public QQuickImageProvider
{
public:
    static inline const QString providerId = QStringLiteral("effects");

    explicit EffectsImageProvider()
        : QQuickImageProvider(QQuickImageProvider::ImageType::Image,
                              QQmlImageProviderBase::ForceAsynchronousImageLoading)
    {
    }

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};

/**
 * helper to craft urls for the EffectsImageProvider from QML
 */
class Effects : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    enum Effect
    {
        RectDropShadow = 1,
        RoundedRectDropShadow,
        DoubleRoundedRectDropShadow,
        VolumeSliderGradient
    };
    Q_ENUM(Effect)

    using QObject::QObject;

    Q_INVOKABLE static QUrl url(Effect effect, const QVariantMap& properties);
};

#endif // EFFECTS_IMAGE_PROVIDER_HPP
