-- Explicit, account-scoped downloads. Each service has one bounded snapshot.
-- Only article fields go to disk. A failed replacement keeps the old copy.
local View=require("readingroom_ui")
local UI=require("ui/uimanager")
local Info=require("ui/widget/infomessage")
local job=require("readingroom_job")
local Offline={}
local names={newsblur="NewsBlur",instapaper="Instapaper"}
local maximum,limit=20,5*1024*1024
local function notice(s) UI:show(Info:new{text=s,timeout=4}) end

local function account(owner,service)
    if service=="instapaper" then
        local plugin=owner.ui.instapaper
        if plugin and plugin:isLoggedIn() then return plugin,plugin.oauth_token end
    elseif owner.ui.rssreader then
        local accounts=owner.ui.rssreader.accounts
        for _,a in ipairs(accounts:getAccounts()) do
            if a.type=="newsblur" then
                local client=accounts:getNewsBlurClient(a)
                if client then return client,client:getCredentials() end
            end
        end
    end
end

local store=require("readingroom_store")
local location,write=store.location,store.write
local function load(owner,service)
    local _,id=account(owner,service)
    if id then return store.read(location(service,id)) end
end

function Offline.remove(owner,bookmark)
    local snapshot=load(owner,"instapaper")
    if not snapshot then return end
    for index,item in ipairs(snapshot.stories) do
        if item.id==tostring(bookmark) then
            table.remove(snapshot.stories,index)
            local _,id=account(owner,"instapaper")
            return write(location("instapaper",id),snapshot)
        end
    end
end

local function collect(client,service)
    local news=service=="newsblur"
    local stories,bytes,skipped={},0,0
    local ok,batch
    if news then
        ok,batch=client:fetchStories("__newsblur_all_unread__",{read_filter="unread",page=1})
        batch=ok and batch.stories
    else
        local api=setmetatable({settings={saveSetting=function()end,flush=function()end}},{__index=client})
        client=api
        ok,batch=api:apiListBookmarks("unread",maximum,0)
    end
    if not ok or type(batch)~="table" then return false end
    for i,b in ipairs(batch) do
        if i>maximum then break end
        local body=b.story_content or b.content
        local link=b.story_permalink or b.permalink or b.url
        if news then
            local feed=tostring(b.story_feed_id or b.feed_id or "")
            if b.story_hash and (not body or body=="" or G_reader_settings:readSetting("readingroom_full_text_"..feed)) then
                local success,data=client:authorizedRequest{method="GET",redirect=false,follow_redirects=false,
                    url=client.BASE_URL.."/rss_feeds/original_text?story_hash="..require("socket.url").escape(b.story_hash)}
                if success and type(data)=="table" and type(data.original_text)=="string" and data.original_text:find("%S") then
                    body=data.original_text
                end
            end
        else
            local success,html=pcall(client.apiGetArticleHtml,client,b)
            if success and type(html)=="string" then
                body=html:match("<[Bb][Oo][Dd][Yy][^>]*>(.-)</[Bb][Oo][Dd][Yy]%s*>") or html
            end
        end
        if type(body)=="string" and body:gsub("<[^>]*>",""):find("%S") and bytes+#body<limit*.85 then
            bytes=bytes+#body
            stories[#stories+1]={id=tostring(b.bookmark_id or b.story_hash),
                story_title=b.story_title or b.title or link or "Untitled",story_permalink=link,
                story_content=body,author=type(b.author)=="string" and b.author or nil,
                timestamp=tonumber(b.timestamp or b.pubtime or b.time),source=b.feed_title or
                    (link and link:match("^https?://([^/]+)")) or names[service]}
        else skipped=skipped+1 end
    end
    if #stories==0 then return false,#batch==0 and "empty" or "failed" end
    return true,{stories=stories,updated=os.time(),skipped=skipped}
end

function Offline.download(owner,service)
    local client,id=account(owner,service)
    if not client or not id then return notice("Sign in to "..names[service].." first.") end
    if owner.downloading then return notice("A download is already running.") end
    View.connected(function()
        local active,key=account(owner,service)
        if owner.downloading or client~=active or key~=id then return end
        owner.downloading=service
        notice("Saving unread "..names[service].." articles…")
        job(function()return collect(client,service)end,function(ok,result)
            owner.downloading=nil
            local _,current=account(owner,service)
            if current~=id then return end
            if result=="empty" then return notice("No unread articles. Previous download kept.") end
            if not ok or not write(location(service,id),result) then
                return notice("Download failed. Check Wi-Fi and available space.")
            end
            notice(#result.stories.." saved for offline reading."..(result.skipped>0 and " "..result.skipped.." skipped." or ""))
        end)
    end)
end

function Offline.list(owner,service,page)
    local snapshot=load(owner,service)
    if not snapshot or #snapshot.stories==0 then return notice("Download unread articles first.") end
    local rows={}
    local stories=snapshot.stories
    local start=(page-1)*6+1
    for i=start,math.min(start+5,#stories) do
        local item=stories[i]
        local title=item.story_title:gsub("%s+"," ")
        if #title>95 then title=require("util").fixUtf8(title:sub(1,92),"").."…" end
        rows[#rows+1]={title,function()
            local browser={owner=owner,section="offline",back=function() Offline.list(owner,service,page) end}
            if not require("readingroom_article").open(browser,item,item.source,View.painter,i) then
                notice("Couldn’t open the saved text.")
            end
        end}
    end
    if start>1 then rows[#rows+1]={"Previous",function()Offline.list(owner,service,page-1)end} end
    if start+5<#stories then rows[#rows+1]={"Next",function()Offline.list(owner,service,page+1)end} end
    rows[#rows+1]={"Back",function()Offline.menu(owner)end}
    owner:choices(names[service].." · "..page.." / "..math.ceil(#stories/6),rows)
end

function Offline.menu(owner)
    local rows={}
    for _,service in ipairs({"newsblur","instapaper"}) do
        local snapshot=load(owner,service)
        if snapshot and #snapshot.stories>0 then
            rows[#rows+1]={names[service].." · "..#snapshot.stories.." saved",function() Offline.list(owner,service,1) end}
        end
        rows[#rows+1]={"Download "..names[service].." unread",function() Offline.download(owner,service) end}
    end
    if owner.ui.rssreader then rows[#rows+1]={"RSS Reader downloads",function()owner.ui.rssreader:onRSSReaderOffline()end} end
    if #rows>3 then
        rows[#rows+1]={"Clear downloads…",function()
            owner:choices("Remove Reading Room copies from this device?",{{"Cancel"},{"Remove",function()
                for service in pairs(names) do
                    local _,id=account(owner,service)
                    if id then store.remove(location(service,id)) end
                end
            end}})
        end}
    end
    owner:choices("Offline reading · up to 20 per service",rows)
end
return Offline
