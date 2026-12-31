-- The installed Instapaper plugin owns the account, requests and sync queue.
local View=require("readingroom_ui")
local job=require("readingroom_job")
local UI=require("ui/uimanager")
local Library=require("readingroom_library")
local Queue=require("readingroom_queue")
local Network=require("ui/network/manager")
local Offline=require("readingroom_offline")
local Info=require("ui/widget/infomessage")
local BB=require("ffi/blitbuffer")
local Browser=View:extend{section="instapaper",leftPage=1}
local Saved={}
local black,white,gray,light=BB.COLOR_BLACK,BB.COLOR_WHITE,BB.COLOR_GRAY_4,BB.COLOR_GRAY_B
local builtins={{text="Unread",value="unread"},{text="Starred",value="starred"},{text="Archive",value="archive"}}
local function notice(text) UI:show(Info:new{text=text,timeout=3}) end
local function current(plugin,cache)
    return plugin and plugin:isLoggedIn() and plugin._readingRoom==cache and cache.token==plugin.oauth_token
end
function Saved.available(plugin,cache,state)
    return current(plugin,cache) and cache.lists[state.id]==state and (state.downloaded or os.time()-state.updated<600)
end

-- An in-memory, account-scoped cache. Do not retain every article a user opens.
local function put(bucket,key,value,max,bytes)
    if bytes and #value.html>bytes then bucket[key]=nil; return end
    bucket[key]=value
    -- At most six entries, so even a large article takes a bounded scan.
    while true do
        local count,size,oldest=0,0,nil
        for k,v in pairs(bucket) do
            count=count+1
            size=size+(v.html and #v.html or 0)
            if k~=key and (not oldest or v.used<bucket[oldest].used) then oldest=k end
        end
        if count<=max and (not bytes or size<=bytes) then break end
        bucket[oldest]=nil
    end
end

-- Mirror Instapaper's detached requests. Only the parent saves API negotiation.
function Browser:request(work,done,mutation)
    local plugin,cache=self.plugin,self.cache
    local function active() return UI:isWidgetShown(self) and current(plugin,cache) end
    if not active() then return end
    job(function()
        local api=setmetatable({settings={saveSetting=function()end,flush=function()end}},{__index=plugin})
        local value=work(api)
        return true,{value=value,api_version=api.api_version,v2_confirmed=api.v2_confirmed}
    end,function(ok,result)
        if not current(plugin,cache) or (not mutation and not UI:isWidgetShown(self)) then return end
        self.owner:attempt(function()
            if ok then plugin:adoptApiState(result) end
            done(ok and result.value or nil)
        end)
    end)
end

-- Closing the reader cancels navigation, but a submitted bookmark change
-- still needs to update the list after the server confirms it.
function Browser:load(label,reader,work,done,mutation,fallback)
    local state=self.state
    View.connected(function()
        if self.state~=state or self.loading or (reader and reader.closed)
            or not UI:isWidgetShown(self) or not current(self.plugin,self.cache) then return end
        local ticket={cancelOnClose=not mutation and reader}
        self.loading=ticket
        self.status=label
        if reader then reader.busy=label; UI:setDirty(reader,"ui")
        elseif #state.stories==0 or label~="Opening…" then self:invalidate() end
        self:request(work,function(result)
            if self.loading~=ticket then
                -- A confirmed change still belongs to this account even if
                -- the user has switched folders since submitting it.
                if mutation and result then done(result) end
                return
            end
            self.loading,self.status=nil,nil
            if not result and not UI:isWidgetShown(self) then return end
            if not result or label~="Opening…" then self:invalidate() end
            if ticket.cancelOnClose and reader.closed then return end
            if reader and not reader.closed then
                reader.busy=nil
                UI:setDirty(reader,"ui")
            end
            if result then return done(result) end
            if fallback and fallback() then return end
            notice("Instapaper couldn’t load this. Check Wi-Fi and try again.")
        end,mutation)
    end)
end

function Browser:folders()
    local cache=self.cache
    if self.gettingFolders then return end
    self.gettingFolders=true
    self:request(function(api) return api:apiListFolders() end,function(folders)
        self.gettingFolders=nil
        cache.folders=folders or cache.folders
        cache.folderTime=folders and os.time()
        self:invalidate()
    end)
end

local function storyFor(b,pending)
    local domain=(b.url or ""):match("^https?://([^/]+)")
    local queued=pending[tostring(b.bookmark_id)]
    if queued and (tonumber(queued.progress_timestamp) or 0)>=(tonumber(b.progress_timestamp) or 0) then
        b.progress=queued.progress
    end
    local story={bookmark=b,story_title=(b.title and b.title:find("%S") and b.title) or b.url or "Untitled",story_permalink=b.url,
        author=b.author,timestamp=(tonumber(b.pubtime) or 0)>0 and b.pubtime or b.time,_roomPosition=tonumber(b.progress),
        source=domain and domain:gsub("^www%.","") or "Instapaper"}
    if type(b.image)=="string" and b.image~="" then story._roomImages={original={b.image}} end
    return story
end

-- Keep the normal Unread viewer usable after a restart without Wi-Fi.
-- The separate Offline reading menu remains a read-only library.
function Browser:showDownloads()
    local state=self.state
    if state.id~="unread" or not current(self.plugin,self.cache) then return false end
    local snapshot=Offline.snapshot(self.owner,"instapaper")
    local items,hidden,stars={},{},{}
    for _,entry in ipairs(Queue.pending(self.owner,"instapaper")) do
        if entry.kind=="archive" then hidden[entry.id]=true end
        if entry.kind=="star" then stars[entry.id]=true end
    end
    for _,entry in ipairs(snapshot and snapshot.stories or {}) do
        if not hidden[entry.id] then items[#items+1]=entry end
    end
    if not snapshot or (#items==0 and not next(hidden)) then return false end
    local pending=self.plugin.getPendingProgress and self.plugin:getPendingProgress() or {}
    state.stories,state.seen={},{}
    for i,item in ipairs(items) do
        state.seen[item.id]=true
        state.stories[i]=storyFor({bookmark_id=item.id,url=item.story_permalink,title=item.story_title,
            author=item.author,time=item.timestamp,progress=item.progress,progress_timestamp=item.progress_timestamp,
            starred=stars[item.id] and "1" or item.starred,word_count=item.word_count},pending)
        state.stories[i].download=item
        state.stories[i]._roomImages=item._roomImages
    end
    state.rightPage=math.min(state.rightPage,math.max(1,math.ceil(#items/self.pageSize)))
    state.offset,state.total,state.more=#items,#items,false
    state.downloaded,state.updated,state.used=true,0,os.time()
    put(self.cache.lists,state.id,state,6)
    self:invalidate()
    return true
end

function Browser:library(key,query)
    if not current(self.plugin,self.cache) then return end
    Library.open(self,key,query,function(state,items)
        if not current(self.plugin,self.cache) then return end
        for i,item in ipairs(items) do
            local story=storyFor({bookmark_id=item.id,url=item.story_permalink,title=item.story_title,
                author=item.author,time=item.timestamp,progress=item.progress,progress_timestamp=item.progress_timestamp,
                starred=item.starred,word_count=item.word_count},{})
            story.download,story._roomImages=item,item._roomImages
            state.stories[i],state.seen[item.id]=story,true
        end
        state.total,state.offset=#items,#items
        put(self.cache.lists,state.id,state,6)
        self:invalidate()
        if key=="shuffle" and #items>0 then self:article(1) end
    end)
end

function Browser:onNetworkDisconnected()
    if self.state and not self.state.downloaded and UI:getTopmostVisibleWidget()==self then self:showDownloads() end
end

function Browser:onNetworkConnected()
    if #Queue.pending(self.owner,"instapaper")==0 and self.state and self.state.id=="unread" and self.state.downloaded and not self.loading and UI:isWidgetShown(self) then
        self:fetch(false)
    end
end

function Browser:applyLengths()
    local state,words=self.state,self.cache.words
    if not state or not words then return end
    local changed=false
    for i=(state.rightPage-1)*self.pageSize+1,math.min(state.rightPage*self.pageSize,#state.stories) do
        local story=state.stories[i]
        local b=story.bookmark
        local count=words[tostring(b.bookmark_id)]
        if count and (tonumber(b.word_count) or 0)<=0 then b.word_count=count;changed=true end
    end
    return changed
end

-- Fill gaps only for visible entries. Prefer the unread mirror and its
-- running sync to another parse request. Stop as soon as the page changes.
function Browser:measurePage()
    if not UI.scheduleIn or self.measuring or not self.state then return end
    self.measuring=true
    UI:scheduleIn(.8,function()
        self.measuring=nil
        if UI:getTopmostVisibleWidget()~=self or not current(self.plugin,self.cache) or self.loading then return end
        if self:applyLengths() then self:invalidate() end
        local state=self.state
        if self.owner.downloads and self.owner.downloads.instapaper then return end
        local online=not Queue.offline() and G_reader_settings:readSetting("readingroom_auto_download")~=false
        local story
        for i=(state.rightPage-1)*self.pageSize+1,math.min(state.rightPage*self.pageSize,#state.stories) do
            local item=state.stories[i]
            if View.minutes(item)=="" and not item.checkedLength and (online or not item.checkedDisk) then
                story=item
                break
            end
        end
        if not story then return end
        local b=story.bookmark
        local id=tostring(b.bookmark_id)
        local cached=self.cache.bodies[id]
        self.measuring=true
        self:request(function(api)
            local html=cached and cached.html or Offline.instapaperBody(self.owner,id)
            local parsed=false
            if not html and online then
                html=require("readingroom_images").instapaperBody(api:apiGetArticleHtml(b),b.url)
                parsed=true
            end
            if not html then return {} end
            local result={}
            View.minutes(result,html)
            return {count=result._words,html=parsed and html or nil}
        end,function(result)
            self.measuring=nil
            story.checkedDisk=true
            story.checkedLength=online or nil
            if result and result.count and result.count>0 then
                Offline.rememberLength(self.plugin,{id=id,word_count=result.count})
                if result.html then
                    put(self.cache.bodies,id,{html=result.html,created=os.time(),used=os.time()},6,5*1024*1024)
                end
                if self:applyLengths() then self:invalidate() end
            end
            self:measurePage()
        end)
    end)
end

function Browser:fetch(append,reader,refill)
    local state=self.state
    local offset=append and state.offset or 0
    self:load(append and "Loading more…" or "Updating…",reader,function(api)
        local limit=api:usesV2() and 50 or api.article_limit or 50
        -- The v2 plugin drops word counts during normalization. Capture them
        -- on this detached request only, without downloading each article.
        local counts={}
        local request=api.apiRequestV2
        if request then
            function api:apiRequestV2(...)
                local success,data,code,err=request(self,...)
                if success and type(data)=="table" then
                    for _,item in ipairs(data.bookmarks or {}) do
                        counts[tostring(item.id)]=tonumber(item.word_count)
                    end
                end
                return success,data,code,err
            end
        end
        local ok,items,count,total,stopAt
        while true do
            ok,items,count,total=api:apiListBookmarks(state.id,limit,offset)
            if not ok then return end
            -- Deleted IDs consume slots on v2 pages. A page can contain
            -- no bookmarks even when the following page has live ones.
            if #items>0 or not api:usesV2() or not count or count<=0
                or (total and offset+count>=total) or (not total and count<limit) then break end
            -- Bound retries for an endpoint repeating empty pages without a total.
            stopAt=stopAt or total or (offset+10*limit)
            offset=offset+count
            if offset>=stopAt then return end
        end
        for _,item in ipairs(items) do
            if (tonumber(item.word_count) or 0)<=0 then item.word_count=counts[tostring(item.bookmark_id)] end
        end
        count=count or #items
        return {items=items,offset=offset+count,total=total,more=api:usesV2() and count>0
            and ((total and offset+count<total) or (not total and count>=limit))}
    end,function(batch)
        if not append then
            state.stories,state.seen,state.rightPage={},{},1
            self.wraps={}
        end
        local pending=self.plugin.getPendingProgress and self.plugin:getPendingProgress() or {}
        local n=#state.stories
        for _,b in ipairs(batch.items) do
            local key=tostring(b.bookmark_id)
            if b.bookmark_id and not state.seen[key] then
                state.seen[key]=true
                local story=storyFor(b,pending)
                local body=self.cache.bodies[key]
                if body then View.minutes(story,body.html) end
                table.insert(state.stories,story)
            end
        end
        state.offset,state.total,state.more=batch.offset,batch.total,batch.more and #state.stories>n
        state.downloaded=nil
        self:applyLengths()
        state.updated,state.used=os.time(),os.time()
        put(self.cache.lists,state.id,state,6)
        if append then
            if refill then return end
            if reader then self:article(reader.index+1,false,reader)
            elseif n%self.pageSize==0 then self:page(false,1) end
        elseif not self.cache.folderTime or os.time()-self.cache.folderTime>=600 then self:folders() end
    end,false,function()
        return not append and (state.downloaded or (#state.stories==0 and self:showDownloads()))
    end)
end

function Browser:select(id)
    if self.state and self.state.id==id and (self.loading or self.state.updated) then return end
    self.loading,self.status=nil,nil
    self.wraps={}
    local state=self.cache.lists[id] or {id=id,stories={},rightPage=1}
    self.state=state
    state.used=os.time()
    state.rightPage=math.min(state.rightPage,math.max(1,math.ceil(#state.stories/self.pageSize)))
    self:invalidate()
    if id=="library" then
        if not state.view then return self:select("unread") end
        return
    end
    if id=="unread" and Queue.offline() and (state.downloaded or self:showDownloads()) then return end
    if not state.updated or state.used-state.updated>=600 then
        if id=="unread" and (state.downloaded or (#state.stories==0 and self:showDownloads()))
            and Network.isConnected and not Network:isConnected() then return end
        self:fetch(false)
    end
end

function Browser:refresh()
    if self.state.view then return self:library(self.state.view,self.state.query) end
    if self.loading then return end
    self.cache.folderTime=nil
    self.cache.bodies={}
    self:fetch(false)
end

function Browser:page(left,step)
    local s=self.state
    if left then
        self.leftPage=math.max(1,math.min(self.pages,self.leftPage+step))
    else
        local page=s.rightPage+step
        if page>0 and (page-1)*self.pageSize<#s.stories then s.rightPage=page
        elseif page>s.rightPage and s.more and not self.loading then return self:fetch(true) end
    end
    self:invalidate()
end

-- Both the article toolbar and the headline menu use the same confirmation
-- and refresh path. An archived article cannot be archived a second time.
function Browser:manage(story,action,reader)
    if self.loading or not current(self.plugin,self.cache) then return end
    local deleting=action=="delete"
    if not deleting and (action~="archive" or self.state.id=="archive") then return end
    local function apply()
        local function finish(queued)
            if reader and not reader.closed then
                if deleting then reader.moved=false end
                reader:close()
            end
            local id=tostring(story.bookmark.bookmark_id)
            for folder,list in pairs(self.cache.lists) do
                if deleting or (folder~="starred" and folder~="archive") then
                    for i,item in ipairs(list.stories) do
                        if tostring(item.bookmark.bookmark_id)==id then
                            table.remove(list.stories,i)
                            list.seen[id]=nil
                            list.offset=math.max(0,list.offset-1)
                            if list.total then list.total=math.max(0,list.total-1) end
                            list.rightPage=math.min(list.rightPage,math.max(1,math.ceil(#list.stories/self.pageSize)))
                            break
                        end
                    end
                end
            end
            if not queued then pcall(Offline.remove,self.owner,id) end
            if deleting then
                self.cache.bodies[id]=nil
                if self.plugin.removeQueuedReadingProgress then
                    self.plugin:removeQueuedReadingProgress(id,os.time())
                end
            else self.cache.lists.archive=nil end
            self:invalidate()
            if self.owner.active and self.owner.active~=self and self.owner.active.cache==self.cache then
                self.owner.active:invalidate()
            end
            if UI:isWidgetShown(self) and self.state.more and #self.state.stories==0 then self:fetch(true,nil,true) end
        end
        if Queue.offline() then
            if deleting then return notice("Connect to delete this article.") end
            if Queue.add(self.owner,"instapaper",{kind="archive",id=tostring(story.bookmark.bookmark_id)}) then
                return finish(true)
            end
            return notice("Couldn’t queue the archive.")
        end
        self:load(deleting and "Deleting…" or "Archiving…",reader,function(api)
            return api:apiBookmarkAction(action,story.bookmark.bookmark_id)
        end,function()finish(false)end,true)
    end
    if deleting then
        self.owner:choices("Delete from Instapaper?",{{"Cancel"},{"Delete",apply}})
    else
        apply()
    end
end

function Browser:actions(story)
    local rows={}
    if tonumber(story.bookmark.starred)~=1 then
        table.insert(rows,{"Star",function() self:star(story) end})
    end
    if self.state.id~="archive" then
        table.insert(rows,{"Archive",function() self:manage(story,"archive") end})
    end
    table.insert(rows,{"Delete…",function() self:manage(story,"delete") end})
    self.owner:choices(story.story_title,rows)
end

function Browser:star(story,reader)
    local bookmark=story.bookmark
    if tonumber(bookmark.starred)==1 then return end
    local function finish()
        bookmark.starred="1"
        for _,list in pairs(self.cache.lists) do
            for _,other in ipairs(list.stories) do
                if tostring(other.bookmark.bookmark_id)==tostring(bookmark.bookmark_id) then other.bookmark.starred="1" end
            end
        end
        self.cache.lists.starred=nil
        if reader and not reader.closed then UI:setDirty(reader,"ui") end
    end
    if Queue.offline() then
        if Queue.add(self.owner,"instapaper",{kind="star",id=tostring(bookmark.bookmark_id)}) then return finish() end
        return notice("Couldn’t queue the star.")
    end
    self:load("Starring…",reader,function(api)
        return api:apiBookmarkAction("star",bookmark.bookmark_id)
    end,finish,true)
end

function Browser:saveProgress(story)
    if not current(self.plugin,self.cache) then return end
    local id=story.bookmark.bookmark_id
    for _,s in pairs(self.cache.lists) do
        for _,other in ipairs(s.stories) do
            if tostring(other.bookmark.bookmark_id)==tostring(id) then other._roomPosition=story._roomPosition end
        end
    end
    self.cache.positions=self.cache.positions or {}
    self.cache.positions[tostring(id)]={progress=story._roomPosition,progress_timestamp=os.time()}
    self.plugin:queueReadingProgress(id,story._roomPosition,os.time())
    if not Queue.offline() then self.plugin:backgroundSync({silent=true}) end
end

function Browser:adjacent(reader,step)
    if reader.busy or reader.closed then return end
    local i=reader.index+step
    if i>#self.state.stories and self.state.more then return self:fetch(true,reader) end
    self:article(i,false,reader)
end

function Browser:article(i,held,previous)
    local story=self.state.stories[i]
    if self.loading and self.loading.cancelOnClose and self.loading.cancelOnClose.closed then
        self.loading,self.status=nil,nil
    end
    -- A cold-start refresh must not block a tap on downloaded text.
    if story and story.download and self.loading and self.status=="Updating…" then
        self.loading,self.status=nil,nil
    end
    if not story or self.loading or not current(self.plugin,self.cache) then return end
    if held then return self:actions(story) end
    local id=tostring(story.bookmark.bookmark_id)
    local function open(body)
        body.used=os.time()
        story.author=body.author or story.author
        story.story_content=body.html
        View.minutes(story,body.html)
        Offline.rememberLength(self.plugin,{id=id,word_count=story._words})
        local ok,opened=pcall(function()
            return require("readingroom_article").open(self,story,story.source,View.painter,i,previous)
        end)
        story.story_content=nil
        if not ok or not opened then return notice("Couldn’t open this article.") end
        self.state.rightPage=math.ceil(i/self.pageSize)
        self.owner:remember(self,story,i)
    end
    local cached=self.cache.bodies[id]
    if cached and os.time()-cached.created<600 then return open(cached) end
    -- Read only this bookmark's text, without decoding the entire index.
    local ok,downloaded=pcall(Offline.instapaperBody,self.owner,id)
    if ok and downloaded then
        local body={html=downloaded,created=os.time(),used=os.time()}
        put(self.cache.bodies,id,body,6,5*1024*1024)
        return open(body)
    end
    self:load("Opening…",previous,function(api)
        local b=story.bookmark
        local html=require("readingroom_images").instapaperBody(api:apiGetArticleHtml(b),b.url)
        if not html then return end
        return {html=html,author=b.author,created=os.time(),used=os.time()}
    end,function(body)
        put(self.cache.bodies,id,body,6,5*1024*1024)
        open(body)
    end)
end

function Browser:draw(bb)
    local text,rect,icon=self:header(bb)
    local w,col,s=self.w,self.split,self.state
    self:applyLengths()
    local rows={builtins[1],builtins[2],builtins[3]}
    if not self.cache.folders or #self.cache.folders>0 then
        rows[4]={text="Folders",heading=true}
        for _,f in ipairs(self.cache.folders or {}) do table.insert(rows,f) end
        if not self.cache.folders then rows[5]={text=self.gettingFolders and "Loading…" or "Load folders"} end
    end
    Library.rows(rows,s)
    self.pages=math.ceil(#rows/self.sourceSize)
    self.leftPage=math.min(self.pages,self.leftPage)
    rect(col,80,2,self.h-80,black)
    local rowH=self.body/self.sourceSize
    for i,node in ipairs(rows) do
        local active=node.selected or node.value==s.id
        local row=i-1-(self.leftPage-1)*self.sourceSize
        if row>=0 and row<self.sourceSize then
            local y=self.start+row*rowH
            if active then rect(0,y,col,rowH,black) end
            if node.heading then
                text(node.text,"NotoSans-Bold.ttf",23,18,y+rowH/2,col-32)
                rect(0,y+rowH-2,col,2,black)
            else
                local count=active and s.total
                text(node.text,active and "tfont" or "cfont",23,20,y+rowH/2,col-(count and 100 or 40),nil,
                    active and white or (node.value or node.localView) and black or gray,true)
                if count then text(tostring(count),"tfont",19,col-16,y+rowH/2,70,"right",white) end
                if not active then rect(0,y+rowH-1,col,1,light) end
                self:hit(0,y,col,rowH,function()
                    if node.localView then self:library(node.localView)
                    elseif node.value then self:select(node.value)
                    elseif not self.cache.folders then View.connected(function() self:folders() end) end
                end)
            end
        end
    end
    local x,area=col+22,w-col-46
    if #s.stories==0 then
        text(self.status or s.empty or (s.updated and "No articles here" or "Refresh to retry"),
            "NotoSans-Regular.ttf",30,x+area/2,self.h/2,area,"center",gray)
    end
    for row=1,self.pageSize do
        local idx=(s.rightPage-1)*self.pageSize+row
        local story=s.stories[idx]
        if not story then break end
        self:headline(text,rect,row,idx,story.source,story.story_title,story)
        if View.minutes(story)=="" and not story.checkedLength then self:measurePage() end
    end
    self:footer(text,rect,icon,self.leftPage,self.pages,s.rightPage,s.more or s.rightPage*self.pageSize<#s.stories)
end

function Browser:paintTo(bb)
    local ok,err=pcall(self.paint,self,bb)
    if not ok then
        require("logger").warn("Reading Room: Instapaper layout failed",err)
        UI:nextTick(function() self:close(); notice("Instapaper view unavailable. Try again in KOReader.") end)
    end
end

function Saved.show(owner,plugin,folder)
    if not plugin.isLoggedIn or not plugin:isLoggedIn() or not plugin.apiGetArticleHtml then
        plugin._readingRoom=nil
        plugin:onInstapaperUnread()
        return
    end
    if not plugin._readingRoom or not current(plugin,plugin._readingRoom) then
        plugin._readingRoom={token=plugin.oauth_token,lists={},bodies={}}
        Offline.snapshot(owner,"instapaper")
    end
    local browser=Browser:new{owner=owner,plugin=plugin,cache=plugin._readingRoom}
    for i,node in ipairs(browser.cache.folders or {}) do
        if node.value==folder then browser.leftPage=math.ceil((i+4)/browser.sourceSize) end
    end
    UI:show(browser,"ui")
    browser:select(folder or "unread")
    return browser
end
return Saved
