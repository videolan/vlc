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

#include <memory>
#include <initializer_list>

#include <QTest>
#include <QSignalSpy>
#include <QAbstractItemModelTester>

#include "../player/control_list_model.hpp"

class TestQtControlListModel : public QObject
{
    Q_OBJECT

    using ControlType = ControlListModel::ControlType;

    static QVariantMap buttonData(ControlType button)
    {
        return QVariantMap{
            { QStringLiteral("id"), static_cast<int>(button) }
        };
    }

    static QVector<int> controlList(std::initializer_list<ControlType> buttons)
    {
        QVector<int> list;
        for (ControlType button : buttons)
            list.append(static_cast<int>(button));
        return list;
    }

private slots:
    void init()
    {
        m_model = new ControlListModel;
        // checks that every insert/move/remove is reported consistently
        m_modelTester = std::make_unique<QAbstractItemModelTester>(m_model);
    }

    void cleanup()
    {
        m_modelTester.reset();
        delete m_model;
    }

    void test_emptyModel()
    {
        QCOMPARE(m_model->rowCount(), 0);
        QVERIFY(m_model->getControls().isEmpty());
    }

    void test_setControlsGetControls()
    {
        const QVector<int> list =
            controlList({ ControlListModel::PLAY_BUTTON,
                          ControlListModel::VOLUME,
                          ControlListModel::QUIT_BUTTON,
                          ControlListModel::WIDGET_SPACER });
        QSignalSpy countSpy(m_model, &ControlListModel::countChanged);

        m_model->setControls(list);

        QCOMPARE(m_model->getControls(), list);
        QCOMPARE(m_model->rowCount(), list.size());
        QCOMPARE(countSpy.count(), 1); // one model reset
    }

    void test_insert()
    {
        QSignalSpy countSpy(m_model, &ControlListModel::countChanged);

        m_model->insert(0, buttonData(ControlListModel::PLAY_BUTTON)); // front
        QCOMPARE(m_model->getControls(),
                 controlList({ ControlListModel::PLAY_BUTTON }));

        m_model->insert(1, buttonData(ControlListModel::STOP_BUTTON)); // end
        QCOMPARE(m_model->getControls(),
                 controlList({ ControlListModel::PLAY_BUTTON,
                               ControlListModel::STOP_BUTTON }));

        m_model->insert(1, buttonData(ControlListModel::OPEN_BUTTON)); // middle
        QCOMPARE(m_model->getControls(),
                 controlList({ ControlListModel::PLAY_BUTTON,
                               ControlListModel::OPEN_BUTTON,
                               ControlListModel::STOP_BUTTON }));

        QCOMPARE(m_model->rowCount(), 3);
        QCOMPARE(countSpy.count(), 3);
    }

    void test_move()
    {
        const ControlType a = ControlListModel::PLAY_BUTTON;
        const ControlType b = ControlListModel::STOP_BUTTON;
        const ControlType c = ControlListModel::OPEN_BUTTON;
        m_model->setControls(controlList({ a, b, c }));

        QSignalSpy moveSpy(m_model, &QAbstractItemModel::rowsMoved);

        m_model->move(0, 2); // down
        QCOMPARE(m_model->getControls(), controlList({ b, c, a }));
        QCOMPARE(moveSpy.count(), 1);

        m_model->move(2, 0); // up
        QCOMPARE(m_model->getControls(), controlList({ a, b, c }));
        QCOMPARE(moveSpy.count(), 2);

        QSignalSpy noopSpy(m_model, &QAbstractItemModel::rowsMoved);
        m_model->move(1, 1); // same spot: nothing to do
        QCOMPARE(m_model->getControls(), controlList({ a, b, c }));
        QCOMPARE(noopSpy.count(), 0);
    }

    void test_removeAndClear()
    {
        const ControlType a = ControlListModel::PLAY_BUTTON;
        const ControlType b = ControlListModel::STOP_BUTTON;
        const ControlType c = ControlListModel::OPEN_BUTTON;
        m_model->setControls(controlList({ a, b, c }));

        QSignalSpy countSpy(m_model, &ControlListModel::countChanged);

        m_model->remove(1);
        QCOMPARE(m_model->getControls(), controlList({ a, c }));
        QCOMPARE(m_model->rowCount(), 2);
        QCOMPARE(countSpy.count(), 1);

        m_model->remove(1); // last element
        QCOMPARE(m_model->getControls(), controlList({ a }));
        QCOMPARE(m_model->rowCount(), 1);
        QCOMPARE(countSpy.count(), 2);

        m_model->clear();
        QVERIFY(m_model->getControls().isEmpty());
        QCOMPARE(m_model->rowCount(), 0);
        QCOMPARE(countSpy.count(), 3);
    }

    void test_dataIdRole()
    {
        m_model->setControls(controlList({ ControlListModel::PLAY_BUTTON,
                                           ControlListModel::VOLUME,
                                           ControlListModel::QUIT_BUTTON }));

        const QModelIndex index = m_model->index(1, 0);
        QVERIFY(index.isValid());

        QCOMPARE(m_model->data(index, ControlListModel::ID_ROLE).toInt(),
                 static_cast<int>(ControlListModel::VOLUME));

        QVERIFY(!m_model->data(index, Qt::DisplayRole).isValid());
        QVERIFY(!m_model->data(index, Qt::UserRole + 1).isValid());

        QVERIFY(!m_model->data(QModelIndex(),
                               ControlListModel::ID_ROLE).isValid());
    }

    void test_setData()
    {
        const ControlType initial = ControlListModel::VOLUME;
        const ControlType updated = ControlListModel::QUIT_BUTTON;
        m_model->setControls(controlList({ ControlListModel::PLAY_BUTTON,
                                           initial,
                                           ControlListModel::OPEN_BUTTON }));

        const QModelIndex index = m_model->index(1, 0);
        QSignalSpy changeSpy(m_model, &QAbstractItemModel::dataChanged);

        QVERIFY(m_model->setData(index, static_cast<int>(updated),
                                 ControlListModel::ID_ROLE));
        QCOMPARE(m_model->data(index, ControlListModel::ID_ROLE).toInt(),
                 static_cast<int>(updated));
        QCOMPARE(changeSpy.count(), 1);

        // writing the same value again reports no change
        QVERIFY(!m_model->setData(index, static_cast<int>(updated),
                                  ControlListModel::ID_ROLE));
        QCOMPARE(changeSpy.count(), 1);
    }

private:
    ControlListModel *m_model = nullptr;
    std::unique_ptr<QAbstractItemModelTester> m_modelTester;
};

QTEST_GUILESS_MAIN(TestQtControlListModel)
#include "test_control_list_model.moc"
