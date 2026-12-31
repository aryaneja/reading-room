local UI=require("ui/uimanager")
local util=require("util")
local store=require("readingroom_store")
local Tools={}
local function plain(html)
    return (util.htmlEntitiesToUtf8(html:gsub("<[^>]*>","")):gsub("%s+"," "):gsub("^ ",""):gsub(" $",""))
end

-- Save only the fraction and identifier, independently of the unread mirror.
function Tools.position(reader,write)
    local story=reader.story
    if reader.browser.section~="newsblur" or not story.story_hash then return end
    local client,id=require("readingroom_offline").account(reader.browser.owner,"newsblur")
    if not id or client~=reader.browser.client then return end
    local file=store.location("newsblur",id)..".positions"
    local rows=(store.read(file) or {}).stories or {}
    for i,row in ipairs(rows) do
        if row.id==story.story_hash then
            if not write then
                story._roomPosition=story._roomPosition or tonumber(row.fraction)
                return
            end
            table.remove(rows,i)
            break
        end
    end
    if write then
        table.insert(rows,1,{id=story.story_hash,fraction=story._roomPosition})
        rows[101]=nil
        store.write(file,{stories=rows})
    end
end

local prefix="https://readingroom.invalid/"
function Tools.decorate(part,body)
    part.notes,part.photos={},{}
    local inside=false
    body=body:gsub("<[^>]+>",function(tag)
        if tag:match("^<a[%s>]") then inside=true
        elseif tag=="</a>" then inside=false
        elseif tag:match("^<img ") then
            local file=tag:match('src="([^"]+)"')
            if file then
                table.insert(part.photos,file)
                if not inside then return '<a href="'..prefix..'photo/'..#part.photos..'">'..tag..'</a>' end
            end
        end
    end)
    -- Keep long or complex notes as regular internal links.
    if body:find('href="#rr-',1,true) then
        for id in body:gmatch('href="#(rr-[^"]+)"') do
            if id:lower():match("^rr%-fn") or id:lower():match("^rr%-note") or id:lower():match("^rr%-endnote") then
                local marker='id="'..id..'"'
                local _,at=body:find(marker,1,true)
                local note=at and body:sub(at+1,at+1800):match("^[^>]*>(.-)</%a+%s*>")
                if note and #note<1200 then
                    local text=plain(note)
                    if text~="" then part.notes[id]=text end
                end
            end
        end
        body=body:gsub('href="#(rr-[^"]+)"',function(id)
            if part.notes[id] then return 'href="'..prefix..'note/'..id..'"' end
        end)
    end
    return body
end
local function photo(reader,n)
    local file=reader.parts[reader.mode].photos[n]
    if not file or not reader.base then return end
    local path=reader.base.."/"..file
    if reader.box.zoom then return reader.box:zoom(path) end
    UI:show(require("ui/widget/imageviewer"):new{file=path,fullscreen=true})
end
function Tools.handle(reader,uri)
    if uri:sub(1,#prefix)~=prefix then return false end
    local target=uri:sub(#prefix+1)
    local n=tonumber(target:match("^photo/(%d+)$"))
    local note=reader.parts[reader.mode].notes[target:match("^note/(.+)$")]
    if n then photo(reader,n)
    elseif note then UI:show(require("ui/widget/infomessage"):new{text=note}) end
    return true
end
function Tools.contents(reader,page)
    local rows={}
    local part=reader.parts[reader.mode]
    local owner=reader.browser.owner
    local function go(n) reader:turn(n-reader.box.page_number) end
    rows[1]={"Beginning",function()go(1)end}
    for heading in part.html:gmatch("<h[1-6][^>]*>(.-)</h[1-6]>") do
        local title=plain(heading)
        if title~="" then
            rows[#rows+1]={title,function()
                local box=reader.box
                for i=1,box.page_count do
                    if box:_findMatchesOnPage(i,title) then return go(i) end
                end
                UI:show(require("ui/widget/infomessage"):new{text="Heading unavailable in this layout.",timeout=2})
            end}
        end
    end
    for i=1,#part.photos do rows[#rows+1]={"Image "..i,function()photo(reader,i)end} end
    local menu={}
    for i=(page-1)*6+1,math.min(#rows,page*6) do menu[#menu+1]=rows[i] end
    if page>1 then menu[#menu+1]={"Previous",function()Tools.contents(reader,page-1)end} end
    if page*6<#rows then menu[#menu+1]={"More",function()Tools.contents(reader,page+1)end} end
    menu[#menu+1]={"End",function()go(reader.box.page_count)end}
    owner:choices("Article contents",menu)
end
return Tools
