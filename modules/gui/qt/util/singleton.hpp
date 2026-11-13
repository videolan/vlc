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

#endif // include-guard
