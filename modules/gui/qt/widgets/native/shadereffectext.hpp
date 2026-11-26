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
#ifndef SHADEREFFECTEXT_HPP
#define SHADEREFFECTEXT_HPP

#if !__has_include(<QtQuick/private/qquickshadereffect_p.h>)
#error "You need private Qt Quick headers to make use of this class!"
#endif

#include <QtQuick/private/qquickshadereffect_p.h>

#include <QSGMaterial>

class ShaderEffectExt : public QQuickShaderEffect
{
    Q_OBJECT

    // This property is only respected when the vertex shader is custom:
    Q_PROPERTY(bool requiresFullMatrix MEMBER m_requiresFullMatrix NOTIFY requiresFullMatrixChanged FINAL)

    // Override the property since it uses `REVISION` where it becomes a problem because
    // it makes the base type coupled with the `QtQuick` version.
    Q_PROPERTY(bool supportsAtlasTextures READ supportsAtlasTextures WRITE setSupportsAtlasTextures NOTIFY supportsAtlasTexturesChanged FINAL)

    QML_ELEMENT

public:
    ShaderEffectExt(QQuickItem *parent = nullptr)
        : QQuickShaderEffect(parent)
    {
        connect(this, &ShaderEffectExt::requiresFullMatrixChanged, this, &QQuickItem::update);
    }

signals:
    void requiresFullMatrixChanged(bool);

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *updatePaintNodeData) override
    {
        const auto node = QQuickShaderEffect::updatePaintNode(oldNode, updatePaintNodeData);

        if (!vertexShader().isEmpty())
        {
            if (node && node->type() == QSGNode::GeometryNodeType)
            {
                if (const auto geometryNode = static_cast<QSGGeometryNode*>(node))
                {
                    if (const auto material = geometryNode->material())
                    {
                        if (material->flags().testFlag(QSGMaterial::RequiresFullMatrix) != m_requiresFullMatrix)
                        {
                            material->setFlag(QSGMaterial::RequiresFullMatrix, m_requiresFullMatrix);
                            node->markDirty(QSGNode::DirtyMaterial);
                        }
                    }
                }
            }
        }

        return node;
    }

private:
    bool m_requiresFullMatrix = true;
};

#endif // SHADEREFFECTEXT_HPP
