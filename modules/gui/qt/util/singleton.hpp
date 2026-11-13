/*****************************************************************************
 * singleton.hpp: Generic Singleton pattern implementation
 ****************************************************************************
 * Copyright (C) 2009 VideoLAN
 *
 * Authors: Hugo Beauzée-Luyssen <hugo@beauzee.fr>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

#ifndef VLC_QT_SINGLETON_HPP_
#define VLC_QT_SINGLETON_HPP_

#include <cassert>
#include <utility>

#include <QMutex>
#include <QMutexLocker>
#include <QJSEngine>

class QQmlEngine;

/**
 * Declare class T as a global instance
 *
 * The instance is created explicitly using `createInstance` and destroyed
 * using `killInstance`; `getInstance` only retrieves it and returns nullptr
 * when the instance doesn't exist.
 *
 * T needs to be declared as
 * ```
 *  class T : public Singleton<T> {
 *    //friend may be required to access private constructor
 *    friend class Singleton<T>;
 *    ///...
 *  };
 * ```
 */
template <typename T>
class Singleton
{
public:
    /**
     * @brief getInstance retrieve the instance
     * @return the singleton instance, nullptr if it isn't created
     */
    static T* getInstance( void )
    {
        QMutexLocker lock( &m_mutex );
        return m_instance;
    }

    /**
     * @brief createInstance instantiate the singleton
     * this method must be called once before the instance is used
     * @param args constructor arguments
     * @return the singleton instance
     */
    template <class T2 = T, typename... Args>
    static T2* createInstance( Args&&... args )
    {
        QMutexLocker lock( &m_mutex );
        assert( !m_instance );
        T2* obj = new T2( std::forward<Args>( args )... );
        m_instance = obj;
        return obj;
    }

    /**
     * @brief killInstance destroys the singleton instance
     */
    static void killInstance()
    {
        QMutexLocker lock( &m_mutex );
        delete m_instance;
        m_instance = nullptr;
    }

protected:
    Singleton() = default;
    virtual ~Singleton() = default;
    Singleton(const Singleton<T>&) = delete;
    Singleton<T>& operator=(const Singleton<T>&) = delete;

private:
    inline static T* m_instance = nullptr;
    inline static QMutex m_mutex;
};

/**
 * Declare class T as a global instance exposed as a QML singleton
 *
 * This implements the `create` method used by the QML engine to retrieve the
 * singleton (see QML_SINGLETON).
 *
 * The instance needs to be created before the QML engine is started using
 * the `createInstance` method, and needs to be destroyed explicitly using the
 * `killInstance` method. The QML engine never owns the instance.
 *
 * T needs to be declared as
 * ```
 *  class T : public QObject, public QMLSingleton<T> {
 *    Q_OBJECT
 *    QML_ELEMENT
 *    QML_SINGLETON
 *    //friend may be required to access private constructor
 *    friend class QMLSingleton<T>;
 *    ///...
 *  };
 * ```
 *
 * A class that can't (or shouldn't) be a singleton itself, for instance
 * because other instances of the class may exist, can have a global instance
 * exposed as a singleton by declaring a foreign type, the target type is
 * passed as second argument
 * ```
 *  class MainT : public QMLSingleton<MainT, T> {
 *    Q_GADGET
 *    QML_FOREIGN(T)
 *    QML_NAMED_ELEMENT(MainT)
 *    QML_SINGLETON
 *  };
 * ```
 *
 * TODO: Qt 6.12 provides QQmlEngine::setExternalSingletonInstance as an
 * alternative way to register singletons, next time we raise the minimum
 * qt requirement we should evaluate if it using that instead brings some benefits
 */
template<typename T, typename Foreign = T>
class QMLSingleton
{
public:
    /**
     * @brief create method used by the QML engine to retrieve the singleton
     */
    static Foreign* create(QQmlEngine*, QJSEngine* engine)
    {
        QMutexLocker lock( &s_mutex );

        // The instance has to exist before it is used. We cannot replace it.
        assert(s_instance);

        // The engine has to have the same thread affinity as the singleton.
        assert(engine->thread() == s_instance->thread());

        // Explicitly specify C++ ownership so that the engine doesn't delete
        // the instance.
        QJSEngine::setObjectOwnership(s_instance, QJSEngine::CppOwnership);
        return s_instance;
    }

    /**
     * @brief createInstance instantiate the singleton
     * this method must be called once before the engine is started
     * @param args constructor arguments
     * @return the singleton instance
     */
    template <class T2 = Foreign, typename... Args>
    static T2* createInstance( Args&&... args )
    {
        QMutexLocker lock( &s_mutex );
        assert( !s_instance );
        T2* obj = new T2( std::forward<Args>( args )... );
        s_instance = obj;
        return obj;
    }

    /**
     * @brief getInstance retrieve the instance from C++
     * @return the singleton instance, nullptr if it isn't created
     */
    static Foreign* getInstance( void )
    {
        QMutexLocker lock( &s_mutex );
        return s_instance;
    }

    /**
     * @brief killInstance destroys the singleton instance
     * this method must be called once before exit, after the QML engine
     * is destroyed
     */
    static void killInstance()
    {
        QMutexLocker lock( &s_mutex );
        delete s_instance;
        s_instance = nullptr;
    }

protected:
    QMLSingleton() = default;
    virtual ~QMLSingleton() = default;
    QMLSingleton(const QMLSingleton&) = delete;
    QMLSingleton& operator=(const QMLSingleton&) = delete;

private:
    inline static Foreign* s_instance = nullptr;
    inline static QMutex s_mutex;
};

#endif // include-guard
