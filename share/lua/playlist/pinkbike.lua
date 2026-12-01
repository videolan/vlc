
--[[

 Copyright © 2009 the VideoLAN team

 Authors: Konstantin Pavlov (thresh@videolan.org)

 This program is free software; you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation; either version 2 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program; if not, write to the Free Software
 Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
--]]

-- Probe function.
function probe()
    local path = vlc.path:gsub("^www%.", "")
    return (vlc.access == "https" or  vlc.access == "http")
        and string.match( path, "^pinkbike%.com/video/%d+" )
end

-- Parse function.
function parse()
    p = {}
    local video_url,name,arturl
    local prefres = vlc.var.inherit(nil, "preferred-resolution")
    local bestres = nil

    if string.match ( vlc.path, "pinkbike.com/video/%d+" ) then
        while true do
            line = vlc.readline()
            if not line then break end

            -- Try to find video URL
            if string.match(line, "<source") then
                -- Extract video URL
                local quality = tonumber(line:match('data%-quality="(%d+)p"'))
                local url = line:match('src="(https://[^"]+)"')

                if url and quality and (not video_url or
                    (not bestres or
                    ((prefres < 0 or quality <= prefres) and quality > bestres) or
                    (prefres > -1 and bestres > prefres and quality < bestres))) then

                    video_url = url
                    bestres = quality
                end
            end

            if string.match(line, 'property="og:image"') then
                local _,_, found_thumbnail_url = string.find(
                    line,
                    'content="(https://[^"]+)"'
                )
                if found_thumbnail_url then
                    arturl = found_thumbnail_url
                end
            end

            -- Try to find the video's title
            if string.match( line, "<title>(.*)</title>" ) then
                _,_,name = string.find (line, "<title>(.*)</title>")
            end
        end
    end

    if video_url then
        table.insert(p, {
            path = video_url,
            name = name or "Pinkbike Video",
            arturl = arturl
        })
    else
        vlc.msg.err("Pinkbike video not supported")
    end

    return p
end
