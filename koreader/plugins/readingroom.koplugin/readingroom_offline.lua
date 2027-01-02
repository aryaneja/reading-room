-- Unread text is saved in small background batches. A completed scan replaces
-- the index. Until then, keep earlier downloads alongside newly saved articles.
local View=require("readingroom_ui")
local UI=require("ui/uimanager")
local Info=require("ui/widget/infomessage")
local Network=require("ui/network/manager")
local job=require("readingroom_job")
local store=require("readingroom_store")
local Offline={}
local names={newsblur="NewsBlur",instapaper="Instapaper"}
local setting="readingroom_auto_download"
Offline.interval=30*60
local function notice(s) UI:show(Info:new{text=s,timeout=4}) end

local function account(owner,service)
    if service=="instapaper" then
        local plugin=owner.ui.instapaper
        if plugin and plugin.isLoggedIn and plugin:isLoggedIn() then return plugin,plugin.oauth_token end
    elseif owner.ui.rssreader then
        local accounts=owner.ui.rssreader.accounts
        for _,a in ipairs(accounts:getAccounts()) do
            if a.type=="newsblur" then
                local client=accounts:getNewsBlurClient(a)
                if client and client.getCredentials then return client,(client:getCredentials()) end
            end
        end
    end
end

Offline.account=account

-- The last subscription tree is independent of slow or interrupted article
-- downloads. Store the folder hierarchy, publisher labels, site URLs and IDs.
local function publisherFile(owner)
    local client,id=account(owner,"newsblur")
    if not id then return end
    local ok,file=pcall(store.location,"newsblur",id)
    if ok then return file..".publishers",client end
end

function Offline.publisherTree(owner)
    local file=publisherFile(owner)
    local saved=file and store.read(file)
    return saved and saved.tree
end

function Offline.savePublishers(owner,client,roots)
    local file,current=publisherFile(owner)
    if not file or client~=current or G_reader_settings:readSetting(setting)==false then return end
    local function copy(nodes)
        local result={}
        for i,node in ipairs(nodes) do
            result[i]={id=node.id,title=node.title,site=node.site,folder=node.folder,children=node.children and copy(node.children)}
        end
        return result
    end
    store.write(file,{tree=copy(roots),stories={}})
end

local function update(owner,force)
    local view=owner.active
    if not view or UI:getTopmostVisibleWidget()~=view or view.options then return end
    local now=os.time()
    if view.applyLengths and view:applyLengths() then
        view:invalidate()
        return
    end
    if not force and now-(owner.lastProgressPaint or 0)<3 then return end
    local status=Offline.status(owner)
    if not force and owner.lastProgressText==status then return end
    owner.lastProgressText=status
    owner.lastProgressPaint=now
    UI:setDirty(view,"ui",require("ui/geometry"):new{x=0,y=0,w=math.ceil(view.dimen.w*.32),h=math.ceil(80*view.scale)})
end

local function record(owner,service,snapshot)
    owner.offlineStats=owner.offlineStats or {}
    local stats={count=snapshot and #snapshot.stories or 0,updated=snapshot and snapshot.updated}
    owner.offlineStats[service]=stats
end

function Offline.status(owner)
    local current=owner.active and owner.active.section
    local scan=current=="newsblur" and owner.downloads and owner.downloads.newsblur
    if scan and type(scan.cursor)=="table" then
        if scan.phase=="Images" then return "Images · "..scan.count end
        return "Feeds "..scan.cursor.index.."/"..#scan.cursor.feeds
    end
    local count,active,running,errors,stage=0,0,0,0,nil
    for service in pairs(names) do
        local ticket=owner.downloads and owner.downloads[service]
        local stats=owner.offlineStats and owner.offlineStats[service]
        if ticket then
            active=active+ticket.count
            running=running+1
            stage=ticket.phase
        elseif owner.offlineErrors and owner.offlineErrors[service] then errors=errors+1 end
        if stats and not ticket then count=count+stats.count end
    end
    if running>0 then
        return (running==1 and stage or "Syncing").." · "..active
    end
    if errors>0 then return "Retry sync" end
    if owner.scheduledSync and G_reader_settings:readSetting(setting)~=false then return "Checking…" end
    if Network.isConnected and not Network:isConnected() then return "Offline · "..count end
    if count==0 and G_reader_settings:readSetting(setting)==false then return "Auto off" end
    return count.." saved"
end

-- Share lengths across folders and sessions without retaining whole articles
-- in the list cache. A sync can finish while the list is still on screen.
function Offline.rememberLength(client,item)
    local words=tonumber(item.word_count)
    if not words or words<=0 then return end
    local cache=client._readingRoom
    if not cache or cache.token~=client.oauth_token then return end
    cache.words=cache.words or {}
    cache.words[tostring(item.id)]=words
end

local function load(owner,service)
    local client,id=account(owner,service)
    if not id then return end
    local file=store.location(service,id)
    local snapshot=store.read(file)
    record(owner,service,snapshot)
    if snapshot and service=="instapaper" then
        for _,item in ipairs(snapshot.stories) do Offline.rememberLength(client,item) end
    end
    return snapshot,file
end

function Offline.linked(owner,id,url)
    local _,accountId=account(owner,"newsblur")
    if not accountId then return end
    local file=store.location("newsblur",accountId)..".links"
    local body=store.body(file,{id=id})
    if not body then return end
    local original,title,link,html=body:match("^([^\n]*)\n([^\n]*)\n([^\n]*)\n(.+)$")
    if original~=url or not html then return end
    return {story_title=title,story_permalink=link,story_content=html}
end

function Offline.instapaperBody(owner,bookmark)
    local _,id=account(owner,"instapaper")
    if not id then return end
    local html=store.body(store.location("instapaper",id),{id=tostring(bookmark)})
    if html and html:find("%S") then return html end
end

function Offline.snapshot(owner,service)
    local ok,snapshot,file=pcall(load,owner,service)
    if ok then return snapshot,file end
end

function Offline.instapaperItems(owner)
    local snapshot=load(owner,"instapaper")
    return snapshot and snapshot.stories
end

local function bookmarkMetadata(item,b)
    item.starred=b.starred
    item.timestamp=tonumber(b.pubtime) and tonumber(b.pubtime)>0 and tonumber(b.pubtime) or tonumber(b.time) or item.timestamp
    item.progress,item.progress_timestamp=tonumber(b.progress),tonumber(b.progress_timestamp)
    if (tonumber(b.word_count) or 0)>0 then item.word_count=tonumber(b.word_count) end
    item.author=b.author or item.author
end

function Offline.remove(owner,bookmark)
    local id=tostring(bookmark)
    local current=owner.downloads and owner.downloads.instapaper
    if current then current.removed[id]=true end
    local snapshot,file=load(owner,"instapaper")
    if not snapshot then return end
    for index,item in ipairs(snapshot.stories) do
        if item.id==id then
            table.remove(snapshot.stories,index)
            if store.write(file,snapshot) then store.discard(file,id);record(owner,"instapaper",snapshot) end
            return
        end
    end
end

-- A River preview is not an inventory. For an offline mirror use the normal
-- unread list of each active subscription, one page at a time.
local function subscriptions(client)
    local ok,tree=client:buildTree(true)
    if not ok then return false,tree end
    local raw=client.subscriptions_cache
    if raw and raw.authenticated==false then return false,"signed out" end
    if raw and type(raw.feeds)~="table" then return false,"parse" end
    local feeds,seen={},{}
    local function visit(nodes)
        for _,node in ipairs(nodes or {}) do
            if node.kind=="folder" then visit(node.children)
            elseif node.kind=="feed" and not node._virtual and node.id then
                local id,meta=tostring(node.id),node.feed or {}
                local count=(tonumber(meta.nt) or 0)+(tonumber(meta.ps) or 0)
                if not seen[id] and id:match("^%d+$") and meta.active~=false and tonumber(meta.active)~=0
                    and (count>0 or (meta.nt==nil and meta.ps==nil)) then
                    feeds[#feeds+1]={id=id,title=node.title,count=count}
                    seen[id]=true
                end
            end
        end
    end
    visit(tree.children)
    return true,{feeds=feeds,index=1,page=1}
end

-- Compare actual IDs, never counts alone. Hidden stories can make the
-- hash list larger than the visible list. Fetch those feeds normally.
local function reusePublishers(client,scope,existing,file)
    local ids={}
    for _,feed in ipairs(scope.feeds) do ids[#ids+1]="feed_id="..feed.id end
    if #ids==0 or not next(existing) then return {} end
    local query=table.concat(ids,"&")
    if #query>3500 then query="" end -- An unscoped request groups all feeds.
    local ok,data=client:authorizedRequest{method="GET",follow_redirects=false,
        url=client.BASE_URL.."/reader/unread_story_hashes?"..query}
    if not ok then
        local code=tonumber(tostring(data):match("HTTP (%d%d%d)"))
        if code==401 or code==403 or code==429 then return nil,data end
        return {}
    end
    if type(data)~="table" then return {} end
    if data.authenticated==false then return nil,"signed out" end
    local groups=data.unread_feed_story_hashes
    if type(groups)~="table" then return {} end
    local remaining,reused={},{}
    for _,feed in ipairs(scope.feeds) do
        local keys=groups[feed.id]
        local full=G_reader_settings:readSetting("readingroom_full_text_"..feed.id)
        local valid=type(keys)=="table" and #keys>0 and #keys==feed.count
        local seen={}
        if valid then
            for _,key in ipairs(keys) do
                local item=existing[key]
                if seen[key] or not item or item.feed~=feed.id or not item.checked
                    or (full and not item.full) or not store.exists(file,item) then
                    valid=false
                    break
                end
                seen[key]=true
            end
        end
        if valid then
            for _,key in ipairs(keys) do
                reused[#reused+1]={story_hash=key,story_feed_id=feed.id,feed_title=feed.title,
                    _roomImages=existing[key]._roomImages}
            end
        else
            remaining[#remaining+1]=feed
        end
    end
    scope.feeds=remaining
    return reused
end

local function list(client,news,cursor,existing,file)
    if news then
        local byFeed=type(cursor)=="table"
        local feed=byFeed and cursor.feeds[cursor.index]
        local ok,data=require("readingroom_images").fetchStories(client,feed and feed.id or "__newsblur_all_unread__",
            {read_filter="unread",page=byFeed and cursor.page or cursor,background=true})
        if not ok or type(data)~="table" or type(data.stories)~="table" then return false,data end
        if data.limited then
            local success,scope=subscriptions(client)
            if not success then return false,scope end
            if not scope.feeds[1] and #data.stories>0 then return false,"parse" end
            local items={}
            if client.BASE_URL and client.authorizedRequest then
                local reused,err=reusePublishers(client,scope,existing,file)
                if not reused then return false,err end
                items=reused
            end
            return true,{items=items,next=scope.feeds[1] and scope}
        end
        local more=data.more_stories
        -- Hidden stories can leave a publisher page empty even though
        -- NewsBlur explicitly reports another page.
        local again=(#data.stories>0 or (byFeed and more==true)) and more~=false and tonumber(more)~=0
        if not byFeed then return true,{items=data.stories,next=again and cursor+1} end
        for _,story in ipairs(data.stories) do
            story.story_feed_id=story.story_feed_id or feed.id
            story.feed_title=story.feed_title or feed.title
        end
        if again and cursor.page>=400 then return false,"parse" end
        if again then cursor.page=cursor.page+1
        else cursor.index,cursor.page=cursor.index+1,1 end
        return true,{items=data.stories,next=cursor.feeds[cursor.index] and cursor}
    end
    local v2=client:usesV2()
    -- v1 exposes only its first page. v2 offsets include deleted IDs.
    local ok,items,count,total=client:apiListBookmarks("unread",v2 and 50 or 500,cursor)
    if not ok or type(items)~="table" then return false end
    count=count or #items
    local offset=cursor+count
    local more=v2 and count>0 and ((total and offset<total) or (not total and count>=50))
    return true,{items=items,next=more and offset}
end

local function article(client,news,b,includeImages)
    local body=b.story_content or b.content
    local full=false
    if news then
        if b.story_hash and (b.wantFull or not body or body=="") then
            local success,data=client:authorizedRequest{method="GET",redirect=false,follow_redirects=false,
                url=client.BASE_URL.."/rss_feeds/original_text?story_hash="..require("socket.url").escape(b.story_hash)}
            if success and type(data)=="table" and type(data.original_text)=="string" and data.original_text:find("%S") then
                body,full=require("readingroom_images").withFeedVideos(data.original_text,body),true
            end
        end
    else
        local cache=client._readingRoom
        local cached=cache and cache.token==client.oauth_token and cache.bodies[b.key]
        if cached and os.time()-cached.created<600 then
            body,b.author=cached.html,cached.author or b.author
        else
            body=require("readingroom_images").instapaperBody(client:apiGetArticleHtml(b),b.url)
        end
    end
    if type(body)~="string" then return end
    local link=b.story_permalink or b.permalink or b.url
    if not require("readingroom_images").hasContent(body,link,not includeImages) then return end
    local item={id=b.key,_roomImages=b._roomImages or (b.image and {original={b.image}}),
        word_count=tonumber(b.word_count),feed=news and tostring(b.story_feed_id or b.feed_id or "") or nil,
        story_title=b.story_title or b.title or link or "Untitled",story_permalink=link,
        story_content=body,full=full,author=type(b.author)=="string" and b.author or nil,
        timestamp=tonumber(b.timestamp or b.pubtime or b.time),source=b.feed_title or
            (link and link:match("^https?://([^/]+)")) or (news and "NewsBlur" or "Instapaper")}
    if not news then bookmarkMetadata(item,b) end
    if not item.word_count or item.word_count<=0 then
        View.minutes(item,body)
        item.word_count,item._words,item._countBytes=item._words,nil,nil
    end
    return item
end

local function start(owner,service,auto,force)
    if #require("readingroom_queue").pending(owner,service)>0 then
        require("readingroom_queue").drain(owner,service)
        if not auto then notice("Sync pending changes first.") end
        return
    end
    local Cache=require("readingroom_cache")
    local cache=Cache.forService(owner,service)
    local client,id=account(owner,service)
    if not client or not id or id=="" then
        if not auto then notice("Sign in to "..names[service].." first.") end
        return
    end
    owner.downloads=owner.downloads or {}
    local jobs=owner.downloads
    if service=="newsblur" and force and jobs[service] and jobs[service].phase=="Images" then
        jobs[service]=nil
    end
    if jobs[service] then
        if not auto then notice(names[service].." is already syncing.") end
        return
    end
    local file=store.location(service,id)
    local old=store.read(file) or {stories={}}
    record(owner,service,old)
    if service=="instapaper" then
        for _,item in ipairs(old.stories) do Offline.rememberLength(client,item) end
    end
    local started=os.time()
    local news=service=="newsblur"
    if auto and not force and old.updated and started-old.updated<Offline.interval
        and (not news or old.filtered) then return end
    local api=news and client or setmetatable({settings={saveSetting=function()end,flush=function()end}},{__index=client})
    local ticket={removed={},count=0,auto=auto,phase="Checking"}
    if news then ticket.previous,ticket.file,ticket.client=old,file,client end
    jobs[service]=ticket
    update(owner,true)
    local existing,seen,ordered={},{},{}
    for _,item in ipairs(old.stories) do existing[item.id]=item end
    local function active()
        if jobs[service]~=ticket then return false end
        local current,key=account(owner,service)
        if client==current and key==id and (not owner.active or UI:isWidgetShown(owner.active)) then return true end
        jobs[service]=nil
        return false
    end
    local function publish()
        if not news or not ticket.previous then return end
        ticket.previous=nil
        if not ticket.changed then return end
        client._roomRevision=(client._roomRevision or 0)+1
        local view=owner.active
        if view and view.client==client and view.onDownloadsReady then view:onDownloadsReady() end
    end
    local function stop(reason)
        jobs[service]=nil
        owner.offlineErrors=owner.offlineErrors or {}
        owner.offlineErrors[service]=reason
        publish()
        update(owner,true)
        if not news and owner.active and owner.active.measurePage then owner.active:measurePage() end
        if not auto then notice(reason or ticket.count.." saved for offline reading.") end
    end
    local skipped,unavailable=0,0
    local tree=news and client._roomState and client._roomState.roots
    if tree and client._roomState.downloads then tree=nil end
    local function checkpoint(complete)
        local stories={}
        local function append(key)
            if existing[key] and not ticket.removed[key] then stories[#stories+1]=existing[key] end
        end
        for _,key in ipairs(ordered) do append(key) end
        ticket.count=#stories
        if not complete then
            for _,previous in ipairs(old.stories) do
                if not seen[previous.id] then append(previous.id) end
            end
        elseif news then
            table.sort(stories,function(a,b)
                local x,y=tonumber(a.timestamp) or 0,tonumber(b.timestamp) or 0
                if x==y then return a.id<b.id end
                return x>y
            end)
        end
        local snapshot={updated=complete and started or nil,stories=stories,tree=tree or old.tree}
        if news then snapshot.filtered=complete or old.filtered end
        if not store.write(file,snapshot) then
            stop("Can’t save downloads. Check free space.")
            return false
        end
        record(owner,service,snapshot)
        ticket.changed=true
        update(owner)
        if complete then
            -- A reader can keep browsing the previous list until they
            -- accept the update. Its bodies expire on a later scan.
            local keep=stories
            local state=news and client._roomState
            if state and state.file==file then
                keep={}
                for _,item in ipairs(stories) do keep[#keep+1]=item end
                for _,story in ipairs(state.downloads or state.stories) do
                    if story.download then keep[#keep+1]=story.download end
                end
            end
            store.prune(file,keep)
            if news then
                local keep={}
                for _,item in ipairs(stories) do
                    if G_reader_settings:readSetting("readingroom_linked_download_"..(item.feed or "")) then
                        keep[#keep+1]=item
                    end
                end
                store.prune(file..".links",keep)
            end
        end
        return true
    end
    local function run(work,done,readingList)
        if not active() then return end
        if Network.isConnected and not Network:isConnected() then return stop("Offline. Reconnect to finish.") end
        local function finish(ok,result)
            if not active() then return end
            -- Skip a missing subscription or a publisher error after its
            -- retry. Stop the scan on account, connection and rate errors.
            local cursor=ticket.cursor
            if not ok and readingList and news and type(cursor)=="table"
                and (result=="missing" or result=="server" or result=="response" or result=="premium") then
                cursor.index,cursor.page=cursor.index+1,1
                ok,result=true,{items={},unavailable=true,next=cursor.feeds[cursor.index] and cursor}
            end
            if not ok or not result then
                if readingList and news then return stop(require("readingroom_news_request").message(result)) end
                return stop("Download interrupted. Try again later.")
            end
            local success=pcall(done,result)
            if not success then stop("Couldn’t update "..names[service].." downloads.") end
        end
        if news and readingList then require("readingroom_news_request").read(client,"downloads",work,finish)
        else job(work,finish) end
    end
    local function pictures(items,index,done)
        if not items[index] then return done() end
        ticket.phase="Images"
        ticket.details="images · "..index.."–"..math.min(index+2,#items).." of "..#items.." in batch"
        update(owner)
        local last=math.min(index+2,#items)
        if not active() then return end
        if Network.isConnected and not Network:isConnected() then return stop("Offline. Reconnect to finish.") end
        job(function()
            for i=index,last do
                local b=items[i]
                local item=existing[b.key]
                if item then
                    local metadata=b._roomImages or (b.image and {original={b.image}})
                    if cache then pcall(Cache.warm,cache,store.body(file,item),item.story_permalink,metadata) end
                    local link=item.story_permalink
                    if b.getLinked and link and not Offline.linked(owner,item.id,link) then
                        local target=require("readingroom_images").remote(link)
                        if target then
                            local success,page=require("readingroom_links").fetch(target)
                            if success then
                                local text=table.concat({link,page.story_title:gsub("%s+"," "),page.story_permalink,page.story_content},"\n")
                                if store.save(file..".links",item.id,text) and cache then
                                    pcall(Cache.warm,cache,page.story_content,page.story_permalink)
                                end
                            end
                        end
                    end
                end
            end
            return true
        end,function()
            if not active() then return end
            pictures(items,last+1,done)
        end)
    end
    -- Queue only references, never all the HTML. Finish publisher text
    -- before letting a slow image or linked site block the next publisher.
    local deferred={}
    local page
    local function process(batch)
        local todo,photos={},{}
        if batch.unavailable then unavailable=unavailable+1 end
        ticket.phase,ticket.details="Saving",nil
        local added=0
        for _,b in ipairs(batch.items) do
            local key=b.bookmark_id or b.story_hash or b.story_id
            if key and not seen[tostring(key)] then
                key=tostring(key)
                seen[key]=true
                ordered[#ordered+1]=key
                added=added+1
                b.key=key
                b.getLinked=news and G_reader_settings:readSetting("readingroom_linked_download_"..tostring(b.story_feed_id or b.feed_id or ""))
                if news and (cache or b.getLinked) then
                    deferred[#deferred+1]={key=key,getLinked=b.getLinked,_roomImages=b._roomImages}
                elseif cache then photos[#photos+1]=b end
                local cached=existing[key]
                if cached and not news then bookmarkMetadata(cached,b) end
                if news then
                    local state=client._roomState
                    local feed=tostring(b.story_feed_id or b.feed_id or "")
                    local node=state and state.feeds and state.feeds[feed]
                    if node then b.feed_title=node.title end
                    if cached then
                        cached.feed=feed
                        cached.source=b.feed_title or cached.source
                        cached.checked=true
                    end
                end
                local feed=tostring(b.story_feed_id or b.feed_id or "")
                b.wantFull=news and G_reader_settings:readSetting("readingroom_full_text_"..feed)==true
                if not cached or not store.exists(file,cached) or (b.wantFull and not cached.full) then
                    todo[#todo+1]=b
                end
            end
        end
        if #batch.items>0 and added==0 then return stop("Repeated page. Previous downloads kept.") end
        ticket.count=#ordered-#todo-skipped
        update(owner)
        local index=1
        local function chunk()
            if index>#todo then
                if news and #todo==0 and added>0 and not old.filtered and not checkpoint(false) then return end
                return pictures(photos,1,function()
                    if batch.next then return page(batch.next) end
                    local complete=skipped==0 and unavailable==0
                    if not checkpoint(complete) then return end
                    publish()
                    pictures(deferred,1,function()
                        if cache then job(function()Cache.trim(cache);return true end,function()end) end
                        if unavailable>0 then return stop("Some publishers were unavailable. Previous downloads kept.") end
                        if skipped>0 then return stop(skipped.." unavailable. Previous downloads kept.") end
                        stop()
                    end)
                end)
            end
            local last=math.min(index+3,#todo)
            -- Plain NewsBlur feed text needs no additional network calls.
            if news then
                local i=index
                while i<=#todo and not todo[i].wantFull and (todo[i].story_content or "")~="" do i=i+1 end
                last=math.max(last,i-1)
            end
            run(function()
                local items={}
                for i=index,last do
                    local ok,item=pcall(article,api,news,todo[i],cache~=nil)
                    if ok and item then items[#items+1]=item end
                end
                return true,items
            end,function(items)
                skipped=skipped+last-index+1-#items
                for _,item in ipairs(items) do
                    if not ticket.removed[item.id] then
                        if not store.save(file,item.id,item.story_content) then
                            return stop("Download paused. Check free space.")
                        end
                        item.story_content=nil
                        if news then item.checked=true end
                        existing[item.id]=item
                        if not news then Offline.rememberLength(client,item) end
                    end
                end
                index=last+1
                if not checkpoint(false) then return end
                if not news and #items==0 and skipped>=4 then
                    return stop("Instapaper couldn’t supply more text. Try again later.")
                end
                chunk()
            end)
        end
        chunk()
    end
    page=function(cursor)
        ticket.cursor=cursor
        if type(cursor)=="table" then
            ticket.details="publisher "..cursor.index.." of "..#cursor.feeds
        end
        run(function()return list(api,news,cursor,existing,file)end,process,true)
    end
    if not auto then notice("Saving unread "..names[service].." articles…") end
    page(news and 1 or 0)
end

function Offline.auto(owner,force)
    local enabled=G_reader_settings:readSetting(setting)~=false
    local connected=not Network.isConnected or Network:isConnected()
    for _,service in ipairs({"newsblur","instapaper"}) do
        if enabled and connected then start(owner,service,true,force)
        elseif not (owner.offlineStats and owner.offlineStats[service]) then Offline.snapshot(owner,service) end
    end
    update(owner,true)
end

function Offline.download(owner,service)
    View.connected(function()start(owner,service,false,true)end)
end

function Offline.list(owner,service,page)
    local snapshot,file=load(owner,service)
    if not snapshot or #snapshot.stories==0 then return notice("Download unread articles first.") end
    local rows={}
    local stories=snapshot.stories
    page=math.min(page,math.ceil(#stories/6))
    local start=(page-1)*6+1
    for i=start,math.min(start+5,#stories) do
        local item=stories[i]
        local title=item.story_title:gsub("%s+"," ")
        if #title>95 then title=require("util").fixUtf8(title:sub(1,92),"").."…" end
        rows[#rows+1]={title,function()
            local _,id=account(owner,service)
            if not id or store.location(service,id)~=file then return end
            local article={}
            for k,v in pairs(item) do article[k]=v end
            article.story_content=store.body(file,item)
            if not article.story_content then return notice("Missing text. Refresh your downloads.") end
            local browser={owner=owner,section="offline",service=service,back=function() Offline.list(owner,service,page) end}
            if not require("readingroom_article").open(browser,article,item.source,View.painter,i) then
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
    local automatic=G_reader_settings:readSetting(setting)~=false
    rows[#rows+1]={automatic and "Automatic downloads · On" or "Automatic downloads · Off",function()
        G_reader_settings:saveSetting(setting,not automatic)
        if automatic then
            for service,ticket in pairs(owner.downloads or {}) do
                if ticket.auto then owner.downloads[service]=nil end
            end
        else Offline.auto(owner,true) end
        Offline.menu(owner)
    end}
    for _,service in ipairs({"newsblur","instapaper"}) do
        local snapshot=load(owner,service)
        if snapshot and #snapshot.stories>0 then
            local stamp=snapshot.updated and (" · "..os.date("%d %b %H:%M",snapshot.updated)) or " · Partial"
            rows[#rows+1]={names[service].." · "..#snapshot.stories.." saved"..stamp,function() Offline.list(owner,service,1) end}
        end
        local busy=owner.downloads and owner.downloads[service]
        local error=owner.offlineErrors and owner.offlineErrors[service]
        local label=busy and (names[service].." · "..busy.count.." saved · "..(busy.details or busy.phase)) or
            (error and "Retry " or "Download ")..names[service].." unread"
        rows[#rows+1]={label,function()
            if busy then return Offline.menu(owner) end
            Offline.download(owner,service)
        end}
    end
    local queue=require("readingroom_queue")
    local count=#queue.pending(owner,"instapaper")+#queue.pending(owner,"newsblur")
    if count>0 then
        rows[#rows+1]={"Retry pending changes · "..count,function()
            View.connected(function()
                for service in pairs(names) do queue.drain(owner,service) end
            end)
        end}
    end
    local mb=G_reader_settings:readSetting("readingroom_image_mb") or 128
    rows[#rows+1]={"Image cache · "..mb.." MB per account",function()
        local sizes={}
        for _,size in ipairs({32,128,512}) do
            sizes[#sizes+1]={size.." MB",function()
                G_reader_settings:saveSetting("readingroom_image_mb",size)
                Offline.menu(owner)
            end}
        end
        owner:choices("Keep images up to",sizes)
    end}
    if owner.ui.rssreader then rows[#rows+1]={"RSS Reader downloads",function()owner.ui.rssreader:onRSSReaderOffline()end} end
    rows[#rows+1]={"Clear downloads…",function()
        owner:choices("Remove Reading Room copies from this device?",{{"Cancel"},{"Remove",function()
            for service in pairs(names) do
                if owner.downloads then owner.downloads[service]=nil end
                local _,id=account(owner,service)
                if id then
                    local file=store.location(service,id)
                    store.remove(file)
                    record(owner,service,nil)
                    if owner.offlineErrors then owner.offlineErrors[service]=nil end
                    if service=="newsblur" then
                        store.remove(file..".positions")
                        store.remove(file..".publishers")
                        store.remove(file..".links")
                    end
                    pcall(require("readingroom_cache").clear,service,id)
                end
            end
        end}})
    end}
    owner:choices("Offline reading",rows)
end
return Offline
