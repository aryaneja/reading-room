-- A text-only view of an ordinary web page. Never forward account headers,
-- run scripts, or hand arbitrary URL schemes to the operating system.
local Images=require("readingroom_images")
local UI=require("ui/uimanager")
local Info=require("ui/widget/infomessage")
local View=require("readingroom_ui")
local job=require("readingroom_job")
local Links={}
local function notice(s) UI:show(Info:new{text=s,timeout=3}) end

function Links.extract(html,link)
    local function block(tag)
        return "<"..tag.."%f[^%w][^>]*>(.-)</"..tag.."%s*>"
    end
    html=html:gsub("<(/?)([%a]+)",function(s,t)return "<"..s..t:lower() end)
    local title=html:match(block("title"))
    html=html:gsub("<!%-%-.-%-%->","")
    for _,tag in ipairs({"script","style","noscript","header","nav","footer","aside","form","svg"}) do
        html=html:gsub(block(tag),"")
    end
    html=Images.expandVideos(html):gsub(block("iframe"),""):gsub(block("object"),"")
    local body=html:match(block("article")) or html:match(block("main")) or html:match(block("body")) or html
    if not title then title=body:match(block("h1")) end
    if not Images.hasContent(body,link) then return false end
    return true,{story_title=(title or link):gsub("<[^>]*>",""):sub(1,512),
        story_permalink=link,story_content=body}
end

local function fetch(link)
    local http=require("socket.http")
    local time=require("socketutil")
    for _=1,5 do
        local bytes,chunks=0,{}
        time:set_timeout(7,18)
        local ok,success,status,headers=pcall(http.request,{
            url=link,redirect=false,method="GET",headers={["Accept-Encoding"]="identity",Accept="text/html"},
            sink=function(chunk)
                if chunk then
                    bytes=bytes+#chunk
                    if bytes>1500000 then return nil,"Article too large" end
                    chunks[#chunks+1]=chunk
                end
                return 1
            end})
        time:reset_timeout()
        if not ok or not success or not headers then return false end
        if tonumber(status)==200 then
            local mime=headers["content-type"] or "text/html"
            if not mime:lower():find("html",1,true) then return false end
            return Links.extract(table.concat(chunks),link)
        end
        if not tostring(status):match("^30[12378]$") then return false end
        link=Images.remote(headers.location,link)
        if not link then return false end
    end
    return false
end

Links.fetch=fetch
function Links.menu(reader,target,current)
    local link=Images.remote(target,reader.link)
    if not link then return notice("This link can’t be opened.") end
    local owner=reader.browser.owner
    local plugin=owner.ui.instapaper
    local function request(work,done)
        View.connected(function()
            if reader.closed or reader.busy then return end
            reader.busy="Loading…"
            if reader.box then UI:setDirty(reader,"ui") end
            job(work,function(ok,value)
                reader.busy=nil
                if reader.box and not reader.closed then UI:setDirty(reader,"ui") end
                done(ok,value)
            end)
        end)
    end
    local rows={}
    if current~="save" then
        -- InkSurf registers its NetSurf instance with KOReader at startup.
        -- Reuse that instance so its configuration and return path are intact.
        local ns=package.loaded.inksurf_netsurf
        if owner.ui.inksurf and ns and ns.available and ns.run and ns:available() then
            table.insert(rows,{"Open in InkSurf",function()
                View.connected(function()
                    if reader.closed then return end
                    local ok=pcall(ns.run,ns,link)
                    if not ok then notice("InkSurf couldn’t open this link.") end
                    if reader.box and not reader.closed then UI:setDirty(reader,"ui") end
                end)
            end})
        end
    end
    local part=reader.parts and reader.parts[reader.mode]
    local media=part and part.media and part.media[link]
    if current~="save" and (media or Images.youtube(link)) then
        local device=require("device")
        if device.isKindle and device:isKindle() and #link<=2953 then
            table.insert(rows,{media and "Open on phone · QR code" or "Watch on phone · QR code",function()
                local size=device.screen:getSize()
                local edge=math.floor(math.min(size.w,size.h)*.65)
                UI:show(require("ui/widget/qrmessage"):new{text=link,width=edge,height=edge})
            end})
        end
    elseif not current and (reader.depth or 0)<5 then
        local function read()
            local function show(ok,story)
                if reader.closed then return end
                if not ok or not story then return notice("No readable page. Try saving to Instapaper.") end
                local child={owner=owner,section="link",service=reader.browser.service or reader.browser.section,parent=reader,depth=(reader.depth or 0)+1}
                local domain=story.story_permalink:match("^https?://([^/]+)")
                if not require("readingroom_article").open(child,story,domain,View.painter,1) then
                    notice("Couldn’t display the linked page.")
                end
            end
            if reader.story and reader.story.story_hash and link==reader.link then
                local ok,story=pcall(require("readingroom_offline").linked,owner,reader.story.story_hash,link)
                if ok and story then return show(true,story) end
            end
            request(function()return fetch(link)end,show)
        end
        if reader.linkBlog and link==reader.link then return read() end
        table.insert(rows,{"Read here",read})
    end
    local function save()
        if not plugin or not plugin:isLoggedIn() or not plugin.apiAddBookmark then
            return notice("Sign in to Instapaper first.")
        end
        local queue=require("readingroom_queue")
        if queue.offline() then
            if not queue.add(owner,"instapaper",{kind="save",id=link}) then return notice("Couldn’t queue this link.") end
            if link==reader.link then reader.saved=true end
            if reader.box then UI:setDirty(reader,"ui") end
            return notice("Queued for Instapaper.")
        end
        local token=plugin.oauth_token
        request(function()
            if plugin.oauth_token~=token then return false end
            local api=setmetatable({settings={saveSetting=function()end,flush=function()end}},{__index=plugin})
            return api:apiAddBookmark({url=link})
        end,function(ok)
            if ok and plugin.oauth_token==token then
                if link==reader.link then reader.saved=true end
                local unread=plugin._readingRoom and plugin._readingRoom.lists.unread
                if unread then unread.updated=0 end
            end
            notice(ok and "Saved to Instapaper." or "Couldn’t save to Instapaper.")
        end)
    end
    if current=="save" then return save() end
    table.insert(rows,{"Save to Instapaper",save})
    local device=require("device")
    local label=device.isKindle and device:isKindle() and "Kindle browser (exits KOReader)" or "Open in browser"
    table.insert(rows,{label,function()
        if not require("readingroom_device").openBrowser(reader,link) then
            notice("Use the updated Reading Room Library shortcut to open the Kindle browser.")
        end
    end})
    table.insert(rows,{"Cancel"})
    local label=link:match("^[^?#]+") or link
    if #label>96 then label=require("util").fixUtf8(label:sub(1,93),"").."…" end
    if link==reader.link and reader.headline then label=reader.headline.."\n"..label end
    owner:choices(label,rows)
end
return Links
