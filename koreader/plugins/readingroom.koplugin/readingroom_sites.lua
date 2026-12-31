-- Fetch only the public site icon, never an article URL or account headers.
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local lfs=require("libs/libkoreader-lfs")
local Sites={}
local function host(url)
    local name=type(url)=="string" and url:match("^https?://([%w%.%-]+)[/%?#]") or nil
    if not name and type(url)=="string" then name=url:match("^https?://([%w%.%-]+)$") end
    if not name then return end
    name=name:lower()
    if #name>253 or not name:match("%.[a-z]+$") or name:match("%.local$") or name:match("%.internal$") then return end
    return name
end
local signature="\137PNG\r\n\26\n"
local function le(s,i,n)
    local v=0
    for k=i+n-1,i,-1 do v=v*256+s:byte(k) end
    return v
end

-- Accept a small PNG, a PNG in an ICO container, or uncompressed 32-bit
-- Windows icons. Decode the latter to RGBA before passing them to KOReader.
function Sites.image(data)
    if #data>=33 and data:sub(1,8)==signature and data:sub(13,16)=="IHDR" then
        local w,h=le(data:sub(17,20):reverse(),1,4),le(data:sub(21,24):reverse(),1,4)
        if w>0 and w<=512 and h>0 and h<=512 then return data end
    end
    if #data<22 or data:sub(1,4)~="\0\0\1\0" then return end
    local best,score
    for j=0,math.min(31,le(data,5,2)-1) do
        local p=7+j*16
        if p+15>#data then break end
        local size,start=le(data,p+8,4),le(data,p+12,4)+1
        if size>=33 and start+size-1<=#data then
            local block=data:sub(start,start+size-1)
            local side=data:byte(p)
            if side==0 then side=256 end
            if (not score or math.abs(side-32)<score) and
                (block:sub(1,8)==signature or (#block>=40 and le(block,1,4)==40
                and le(block,15,2)==32 and le(block,17,4)==0 and le(block,5,4)==side
                and le(block,9,4)==side*2 and #block>=40+4*side*side)) then
                best,score=block,math.abs(side-32)
            end
        end
    end
    if not best then return end
    if best:sub(1,8)==signature then return Sites.image(best) end
    local w=le(best,5,4)
    local pixels={}
    for y=w-1,0,-1 do
        for x=0,w-1 do
            local p=41+4*(y*w+x)
            local b,g,r,a=best:byte(p,p+3)
            pixels[#pixels+1]=string.char(r,g,b,a)
        end
    end
    return table.concat(pixels),w
end

local function fetch(name,path)
    local http=require("socket.http")
    local time=require("socketutil")
    local parts,bytes={},0
    time:set_timeout(3,6)
    local ok,success,status=pcall(http.request,{
        method="GET",url="https://"..name.."/favicon.ico",redirect=false,
        sink=function(s)
            if s then
                bytes=bytes+#s
                if bytes>256*1024 then return nil,"Too large" end
                parts[#parts+1]=s
            end
            return 1
        end})
    time:reset_timeout()
    if not ok or not success or tonumber(status)~=200 then return end
    local image,w=Sites.image(table.concat(parts))
    if not image then return end
    local tmp=path..".part"
    if w then
        local ffi=require("ffi")
        if not require("ffi/png").encodeToFile(tmp,ffi.cast("const unsigned char*",image),w,w,4) then return end
    else
        local file=io.open(tmp,"wb")
        if not file then return end
        local wrote=file:write(image)
        if not file:close() or not wrote then os.remove(tmp);return end
    end
    return os.rename(tmp,path)
end

local function nextSite(view)
    if view.siteBusy or not UI.scheduleIn or not view.siteCache or not next(view.siteQueue) then return end
    view.siteBusy=true
    UI:scheduleIn(.4,function()
        view.siteBusy=nil
        if UI:getTopmostVisibleWidget()~=view or require("readingroom_queue").offline() then return end
        local current=require("readingroom_cache").forService(view.owner,view.section)
        if not current or not view.siteCache or current.dir~=view.siteCache.dir then return end
        local name,path=next(view.siteQueue)
        if not name then return end
        view.siteQueue[name]=nil
        view.siteBusy=true
        local cache=view.siteCache
        require("readingroom_job")(function()
            if not lfs.attributes(cache.dir) then lfs.mkdir(cache.dir) end
            return fetch(name,path)
        end,function(ok)
            view.siteBusy=nil
            if view.siteCache==cache then
                view.siteQueue[name]=nil
                view.sites[name]=ok and path or false
                if ok and UI:getTopmostVisibleWidget()==view and not view.options then
                    -- Limit e-ink refreshes to the narrow strip of publisher icons.
                    local s=view.scale
                    UI:setDirty(view,"ui",require("ui/geometry"):new{
                        x=math.floor((view.split+18)*s),y=math.floor(view.start*s),
                        w=math.ceil(50*s),h=math.ceil(view.body*s)})
                end
            end
            nextSite(view)
        end)
    end)
end

function Sites.paint(view,text,rect,x,y,story,source)
    local enabled=G_reader_settings:readSetting("readingroom_auto_download")~=false
    if not view.sites or view.siteEnabled~=enabled then
        view.sites,view.siteQueue,view.siteEnabled={},{},enabled
        view.siteCache=require("readingroom_cache").forService(view.owner,view.section)
    end
    local name=host(story.site) or host(story.story_permalink or story.permalink)
    if name and view.siteCache then
        local path=view.sites[name]
        if path==nil then
            local target=view.siteCache.dir.."/"..view.siteCache.sha(name)..".png"
            if lfs.attributes(target,"mode")=="file" then
                path=target
                view.sites[name]=path
            else
                view.siteQueue[name]=target
            end
        end
        nextSite(view)
        if path and pcall(view.siteIcon,nil,x+11,y,23,false,path) then return end
    end
    local letter=(source or ""):match("%w") or "·"
    rect(x,y-11,22,22,BB.COLOR_BLACK)
    text(letter:upper(),"tfont",16,x+11,y,22,"center",BB.COLOR_WHITE)
end
return Sites
