-- NewsBlur browser and per-session list cache. Accounts stay in RSS Reader.
local runJob = require("readingroom_job")
local Images = require("readingroom_images")
local View=require("readingroom_ui")
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local Info=require("ui/widget/infomessage")
local Network = require("ui/network/manager")
local Builder = require("rssreader_menu")
local utils = require("rssreader_menu_utils")
local sync = require("rssreader_offline_sync")
local util = require("util")
local logger = require("logger")

local Browser = View:extend{section="newsblur"}
local News = {}
local sourceSetting = "readingroom_unread_publishers"
local aggregate = "__newsblur_all_unread__"
local black, white, gray, light = BB.COLOR_BLACK, BB.COLOR_WHITE, BB.COLOR_GRAY_4, BB.COLOR_GRAY_B
local function clean(s)
    return (tostring(s or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end
local function notify(message)
    UI:show(Info:new{ text=message, timeout=3 })
end

-- Folder paths distinguish repeated names in different branches. A source
-- filed twice shares a single unread counter.
local function indexTree(root)
    local feeds, order, total = {}, {}, 0
    local function visit(nodes, path)
        local result = {}
        for _, node in ipairs(nodes or {}) do
            if node.kind == "folder" then
                local key = path .. "/" .. clean(node.title)
                local children = visit(node.children, key)
                if #children > 0 then
                    table.insert(result,{title=clean(node.title), folder=key, children=children})
                end
            elseif node.kind == "feed" and not node._virtual and node.id then
                local id, data = tostring(node.id), node.feed or {}
                if not feeds[id] then
                    local count = (tonumber(data.ps) or 0) + (tonumber(data.nt) or 0)
                    feeds[id] = {id=id,title=clean(node.title or id),count=count}
                    table.insert(order,feeds[id])
                    total = total + count
                end
                table.insert(result,feeds[id])
            end
        end
        return result
    end
    local roots = visit(root.children, "")
    feeds[aggregate] = {id=aggregate,title="All unread", count=total}
    return roots, feeds, order
end

function Browser:visibleSources()
    local s = self.state
    local rows = { {node=s.feeds[aggregate],depth=0} }
    -- Count descendants even in folded folders. Filtering must not change
    -- which folders are expanded when the full list returns.
    local function append(nodes,depth,visible)
        local found=false
        for _,node in ipairs(nodes) do
            if node.folder then
                local i=#rows+1
                if visible then rows[i]={node=node,depth=depth} end
                if append(node.children,depth+1,visible and not s.collapsed[node.folder]) then
                    found=true
                elseif visible then
                    rows[i]=nil
                end
            elseif not self.unreadSources or node.count>0 then
                found=true
                if visible then rows[#rows+1]={node=node,depth=depth} end
            end
        end
        return found
    end
    append(s.roots,0,true)
    self.rows = rows
    self.sourcePages = math.max(1,math.ceil(#rows/self.sourceSize))
    s.leftPage = math.min(s.leftPage,self.sourcePages)
end

function Browser:revealSelection()
    local s = self.state
    local function reveal(nodes)
        for _,node in ipairs(nodes) do
            if node.id == s.id then return true end
            if node.folder and reveal(node.children) then
                s.collapsed[node.folder] = nil
                return true
            end
        end
    end
    reveal(s.roots)
    self:visibleSources()
    for i,row in ipairs(self.rows) do
        if row.node.id == s.id then
            s.leftPage = math.ceil(i/self.sourceSize)
            break
        end
    end
end

function Browser:init()
    View.init(self)
    self.unreadSources = G_reader_settings:readSetting(sourceSetting)~=false
    self.builder = Builder:new{ accounts=self.rss.accounts, reader=self.rss }
    -- Only the builder for this screen updates our rows instead of a Menu.
    self.builder._updateStoryEntry = function(_,context,stories,i)
        self:readChanged(stories[i])
    end
    if self.state then
        self:visibleSources()
        self.state.rightPage = math.min(self.state.rightPage,math.max(1,math.ceil(#self.state.stories/self.pageSize)))
    end
end

function Browser:readChanged(story)
    local s = self.state
    local unread = utils.isUnread(story)
    if story._roomUnread == unread then return end
    story._roomUnread = unread
    local key = utils.storyUniqueKey(story)
    local function update(list)
        for _,item in ipairs(list.stories) do
            if item==story or (key and utils.storyUniqueKey(item)==key) then
                list.adjustPage=true
                if item~=story then
                    utils.setStoryReadState(item,not unread)
                    item._roomUnread=unread
                end
            end
        end
    end
    update(s)
    for _,entry in ipairs(s.cache) do update(entry) end
    local delta = unread and 1 or -1
    local id = tostring(story.story_feed_id or story.feed_id or s.id)
    local function change(feed)
        if feed then feed.count = math.max(0,feed.count+delta) end
    end
    if id ~= aggregate then change(s.feeds[id]) end
    change(s.feeds[aggregate])
    local changed=s.feeds[id]
    if self.unreadSources and changed and changed.count<=1 then self:visibleSources() end
    self:invalidate()
end

function Browser:online(label, action)
    self.request = (self.request or 0)+1
    local ticket = self.request
    Network:runWhenConnected(function()
        if not UI:isWidgetShown(self) or ticket ~= self.request then return end
        self.loading = label
        self:invalidate()
        UI:forceRePaint()
        local ok, err = pcall(action)
        self.loading = nil
        if not ok then
            logger.warn("Reading Room: request failed",err)
            notify("Couldn't load NewsBlur. Tap Refresh to try again.")
        end
        self:invalidate()
    end)
end

-- Keep the publisher list usable if fetching a particular feed fails.
function Browser:refresh()
    local function reload()
        self:online("Updating publishers…",function()
            local ok, tree = self.client:buildTree(true)
            if not ok then return notify("Could not update subscriptions. Check Wi-Fi and refresh.") end
            local roots, feeds, order = indexTree(tree)
            local old = self.state
            local first = old and feeds[old.id]
            if not first or (self.unreadSources and first.count==0 and first.id~=aggregate) then
                first=nil
                for _,feed in ipairs(order) do
                    if feed.count > 0 then first=feed; break end
                end
                first = first or (self.unreadSources and order[1] and feeds[aggregate]) or order[1]
            end
            local s = {cache={},updated=os.time(),roots=roots, feeds=feeds, stories={}, leftPage=1, rightPage=1,
                collapsed=old and old.collapsed or {}, id=first and first.id}
            self.state = s
            self.client._roomState=s
            self.wraps={}
            self:revealSelection()
            if first then
                local filter = (first.count > 0 or self.unreadSources) and "unread" or "all"
                if old and old.id==first.id then filter=old.filter end
                self:loadFeed(first.id,filter)
            end
        end)
    end
    if sync.shouldSyncBeforeOpen(self.account.name) then
        sync.autoSync(self.builder,{account=self.account.name,on_done=reload})
    else
        reload()
    end
end

-- Keep the eight most recent publisher/filter combinations. Never put
-- the session, article text, or unread history on disk.
local function remember(s)
    if not s.apiPage or s.apiPage<1 then return end
    local entry={id=s.id,filter=s.filter,stories=s.stories,seen=s.seen,apiPage=s.apiPage,
        rightPage=s.rightPage,more=s.more,batchSize=s.batchSize,adjustPage=s.adjustPage}
    table.insert(s.cache,1,entry)
    local bytes=0
    for i,list in ipairs(s.cache) do
        for _,story in ipairs(list.stories) do
            bytes=bytes+#(story.story_content or "")+#(story._roomFull or "")
        end
        if i>8 or bytes>6*1024*1024 then
            for j=#s.cache,i,-1 do s.cache[j]=nil end
            break
        end
    end
end

function Browser:loadFeed(id,filter)
    local s=self.state
    if s.id==id and s.filter==filter and not s.failed and (self.pending or (s.apiPage or 0)>0) then return end
    remember(s)
    self.ticket=(self.ticket or 0)+1
    self.queued,self.waitingReader=nil,nil
    s.batchSize,s.adjustPage=nil,nil
    s.id,s.filter,s.failed=id,filter,nil
    s.stories,s.seen,s.apiPage,s.rightPage,s.more={}, {},0,1,true
    self.pending=nil
    for i,item in ipairs(s.cache) do
        if item.id==id and item.filter==filter then
            table.remove(s.cache,i)
            for key,value in pairs(item) do s[key]=value end
            s.rightPage=math.min(s.rightPage,math.max(1,math.ceil(#s.stories/self.pageSize)))
            self:invalidate()
            return
        end
    end
    self:fetchBatch()
end

-- At most one list request runs at a time. A newer tap supersedes any
-- queued selection, and an older reply can never paint over the new feed.
function Browser:fetchBatch(advance,reader)
    local s=self.state
    local id,filter,page=s.id,s.filter,s.apiPage+1
    if id==aggregate and filter=="all" then id="__newsblur_all_feeds__" end
    -- The server removes read stories from its unread results. Find the
    -- page containing the first unseen item, including a partial batch.
    if s.adjustPage and filter=="unread" and s.batchSize then
        local remaining=0
        for _,story in ipairs(s.stories) do
            if utils.isUnread(story) then remaining=remaining+1 end
        end
        page=math.min(page,1+math.floor(remaining/s.batchSize))
    end
    local lastPage=s.apiPage
    local ticket=self.ticket
    self:invalidate()
    local function current()
        return UI:isWidgetShown(self) and self.state==s and self.ticket==ticket
    end
    local function start()
        if not current() then return end
        self.busy=true
        runJob(function()
            return Images.fetchStories(self.client,id,{read_filter=filter,page=page})
        end,function(ok,result)
            self.busy=nil
            local nextJob=self.queued
            self.queued=nil
            if nextJob then nextJob() end
            if not current() then return end
            self.pending=nil
            local waiting=self.waitingReader
            self.waitingReader=nil
            if waiting and waiting.closed then waiting=nil end
            if waiting then
                waiting.busy=nil
                UI:setDirty(waiting,"ui")
            end
            self.owner:attempt(function()
                if not ok or not result then
                    s.failed=true
                    self:invalidate()
                    return notify(waiting and "Couldn’t load the next story. Tap Next story to retry."
                        or "Couldn’t load stories. Check Wi-Fi and tap Retry.")
                end
                s.failed=nil
                local before=#s.stories
                if before==0 and result.stories and #result.stories>0 then
                    s.batchSize=#result.stories
                end
                for _,story in ipairs(result.stories or {}) do
                    if utils.appendUniqueStory(s.stories,s.seen,story) then
                        utils.normalizeStoryLink(story)
                        if self.marking and self.marking[utils.storyUniqueKey(story)] then
                            utils.setStoryReadState(story,true)
                        end
                        story._roomUnread=utils.isUnread(story)
                    end
                end
                local more=result.more_stories~=false and result.more_stories~=0
                if #s.stories==before and page<=lastPage and more and #(result.stories or {})>0 then
                    -- An outstanding read may not have reached NewsBlur yet.
                    -- Skip the duplicate batch without losing the open story.
                    page=page+1
                    if waiting then self:waitForNext(waiting) end
                    self.pending="Loading more…"
                    return start()
                end
                s.apiPage=page
                s.adjustPage=nil
                s.more=#s.stories>before and more
                if waiting and UI:isWidgetShown(waiting) then
                    if s.stories[waiting.index+1] then
                        self:article(waiting.index+1,false,false,waiting)
                    else
                        notify("End of stories")
                    end
                elseif advance and s.rightPage==advance and #s.stories>advance*self.pageSize then
                    s.rightPage=advance+1
                end
                self:invalidate()
            end)
        end)
    end
    Network:runWhenConnected(function()
        if not current() then return end
        if reader then
            if reader.closed or reader.busy then return end
            self:waitForNext(reader)
        end
        self.pending=advance and "Loading more…" or "Loading…"
        self:invalidate()
        if self.busy then self.queued=start else start() end
    end)
end

function Browser:select(node, filter)
    local s = self.state
    if node.folder then
        s.collapsed[node.folder] = not s.collapsed[node.folder]
        self:visibleSources()
        self:invalidate()
        return
    end
    filter = filter or (s.id==node.id and s.filter) or (node.count>0 and "unread" or "all")
    self:loadFeed(node.id,filter)
end

function Browser:page(left,step)
    local s = self.state
    if not s then return end
    if left then
        s.leftPage = math.min(self.sourcePages,math.max(1,s.leftPage+step))
    elseif step<0 or s.rightPage*self.pageSize < #s.stories then
        s.rightPage = math.max(1,s.rightPage+step)
    elseif s.more and s.id and not self.pending then
        self:fetchBatch(s.rightPage)
    end
    self:invalidate()
end

function Browser:markRead(story)
    if not utils.isUnread(story) then return end
    local id=story.story_feed_id or story.feed_id or self.state.id
    local key=utils.storyUniqueKey(story)
    if not key or not id or id==aggregate then return end
    self.marking=self.marking or {}
    if self.marking[key] then return end
    self.marking[key]=true
    utils.setStoryReadState(story,true)
    self:readChanged(story)
    runJob(function()
        local ok,result=self.client:markStoryAsRead(id,story)
        return ok and not (type(result)=="table" and tonumber(result.code)==-1)
    end,function(ok)
        self.marking[key]=nil
        if not ok and not utils.isUnread(story) then
            utils.setStoryReadState(story,false)
            self:readChanged(story)
            if UI:isWidgetShown(self) then notify("NewsBlur couldn’t sync this read. It’s still unread.") end
        end
    end)
end

function Browser:waitForNext(reader)
    self.waitingReader=reader
    reader.busy="Loading next story…"
    UI:setDirty(reader,"ui")
end

function Browser:adjacent(reader,step)
    local s=self.state
    local target=reader.index+step
    if reader.busy or reader.closed or s.stories[reader.index]~=reader.story then return end
    if s.stories[target] then
        self:article(target,false,false,reader)
    elseif step>0 and s.more then
        if self.pending then self:waitForNext(reader)
        else self:fetchBatch(nil,reader) end
    end
end

local saved
function Browser:article(i, hold, asDocument, previous)
    local s = self.state
    local stories = s.stories
    local story = stories[i]
    if not story then return end
    local ctx = {feed_type="newsblur", account=self.account,client=self.client,
        refresh=function() self:invalidate() end}
    if s.id~=aggregate then ctx.feed_id=s.id end
    saved = s
    local b = self.builder
    if asDocument then
        b:openStoryDocument(stories,i,ctx)
    elseif hold then
        b:createStoryLongPressMenu(stories,i,ctx,function()
            b:showStory(stories,i,nil,nil,nil,ctx)
        end)
    else
        local feed=s.feeds[tostring(story.story_feed_id or story.feed_id or s.id)]
        local ok,opened=pcall(function()
            return require("readingroom_article").open(self,story,
                feed and feed.title or story.feed_title or "NewsBlur",View.painter,i,previous)
        end)
        if ok and opened then
            s.rightPage=math.ceil(i/self.pageSize)
            self:markRead(story)
            self.owner:remember(self,story,i)
        elseif previous then
            notify("Couldn’t open that story.")
        else
            logger.warn("Reading Room: using RSS Reader preview")
            b:createTapCallback(stories,i,ctx)()
        end
    end
end

function Browser:draw(bb)
    local text,rect,icon=self:header(bb)
    local w,h,col=self.w,self.h,self.split
    local s=self.state
    local start=148
    if not s then
        text(self.loading or "Tap Refresh to load publishers.","cfont",31,w/2,h/2,w-80,"center",gray)
        return
    end
    rect(col,80,2,h-80,black)
    rect(0,start-2,w,2,black)
    text("Publishers","NotoSerif-Bold.ttf",23,16,112,col-182)
    local function sourceTab(name,unread,start,width)
        local active=self.unreadSources==unread
        text(name,active and "tfont" or "cfont",20,start+width/2,112,width-10,"center",active and black or gray)
        if active then rect(start+10,141,width-20,5,black) end
        self:hit(start,80,width,66,function()
            if active then return end
            self.unreadSources=unread
            G_reader_settings:saveSetting(sourceSetting,unread)
            s.leftPage=1
            self:visibleSources()
            for i,item in ipairs(self.rows) do
                if item.node.id==s.id then
                    s.leftPage=math.ceil(i/self.sourceSize)
                    break
                end
            end
            self:invalidate()
        end)
    end
    sourceTab("Unread",true,col-164,100)
    sourceTab("All",false,col-64,64)
    if self.unreadSources and #self.rows==1 then
        text("No unread publishers","cfont",21,col/2,start+130,col-28,"center",gray)
    end
    local x=col+22
    local area=w-x-24
    local function tab(title,filter,offset,span)
        local active=s.filter==filter
        text(title,active and "tfont" or "cfont",23,x+offset,112,span-14,nil,active and black or gray)
        if active then rect(x+offset,141,span-32,5,black) end
        self:hit(x+offset-10,80,span,66,function()
            if s.id and not active then self:select(s.feeds[s.id],filter) end
        end)
    end
    tab("Unread","unread",0,120)
    tab("All stories","all",120,145)
    local status=self.loading or self.pending or (s.failed and "Retry")
    if not status and s.id and s.id~=aggregate then status=s.feeds[s.id].title end
    if status then text(status,"cfont",20,w-24,112,area-268,"right",gray) end
    if s.failed and not self.pending then self:hit(w-190,80,190,66,function() self:fetchBatch(s.apiPage>0 and s.rightPage or nil) end) end

    local leftH=self.body/self.sourceSize
    for row=1,self.sourceSize do
        local item=self.rows[(s.leftPage-1)*self.sourceSize+row]
        if not item then break end
        local node=item.node
        local top=start+(row-1)*leftH
        local cy=top+leftH/2
        local indent=19+math.min(2,item.depth)*12
        if node.folder then
            rect(0,top,col,leftH,BB.COLOR_GRAY_E)
            rect(indent,cy-1,21,3,black)
            if s.collapsed[node.folder] then rect(indent+9,cy-10,3,21,black) end
            text(node.title,"tfont",21,indent+32,cy,col-indent-52,nil,black,true)
        else
            local selected=node.id==s.id
            if selected then rect(0,top,col,leftH,black) end
            local count=node.count>999 and "999+" or tostring(node.count)
            local badge=node.count>0 and #count*15+26 or 5
            local title=node.id==aggregate and s.id==aggregate and s.filter=="all" and "All stories" or node.title
            text(title,selected and "tfont" or "cfont",22,indent,cy,col-indent-badge-10,nil,selected and white or black,true)
            if node.count>0 then text(count,"tfont",19,col-14,cy,badge-10,"right",selected and white or gray) end
            if not selected then rect(0,top+leftH-1,col,1,light) end
        end
        self:hit(0,top,col,leftH,function() self:select(node) end)
    end

    if #s.stories==0 then
        local message=self.pending or not s.id and "No subscriptions" or s.failed and "Unable to load stories"
            or s.filter=="unread" and "You’re caught up" or "No stories here"
        text(message,"NotoSerif-Regular.ttf",34,x+area/2,h/2,area,"center")
        if s.filter=="unread" and not self.pending and not s.failed then
            text("Tap All stories to read older articles.","cfont",25,x+area/2,h/2+62,area,"center",gray)
        end
    end
    for row=1,self.pageSize do
        local idx=(s.rightPage-1)*self.pageSize+row
        local story=s.stories[idx]
        if not story then break end
        local unread=utils.isUnread(story)
        local feed=s.feeds[tostring(story.story_feed_id or story.feed_id or s.id)]
        local source=feed and feed.title or story.feed_title or s.feeds[s.id].title
        if s.id~=aggregate and type(story.author)=="string" and clean(story.author)~="" then
            source=story.author
        end
        local title=utils.replaceRightSingleQuoteEntities(story.story_title or story.title or "Untitled story")
        if story._roomSnippet==nil then
            local raw=story.story_content or story.content
            local sample=type(raw)=="string" and {story_content=raw:sub(1,4096)} or story
            local ok,snippet=pcall(utils.storySnippet,sample,180)
            story._roomSnippet=ok and snippet and util.fixUtf8(snippet,"") or ""
        end
        self:headline(text,rect,row,idx,source,View.age(story.timestamp),title,story._roomSnippet,unread)
    end
    self:footer(text,rect,icon,s.leftPage,self.sourcePages,s.rightPage,s.more or s.rightPage*self.pageSize<#s.stories)
end

function Browser:paintTo(bb)
    local ok,err=pcall(self.draw,self,bb)
    if not ok then
        logger.warn("Reading Room: news layout failed",err)
        UI:nextTick(function()
            self:close()
            notify("News view unavailable. Use All feeds for the original browser.")
        end)
    end
end

function News.show(owner,account,state)
    local rss=owner.ui.rssreader
    local client,err=rss.accounts:getNewsBlurClient(account)
    if not client then return notify(err or "NewsBlur account unavailable") end
    local prior=client._roomState
    if not state and prior and os.time()-prior.updated<600 and prior.apiPage and prior.apiPage>0
        and not sync.shouldSyncBeforeOpen(account.name) then state=prior end
    local browser=Browser:new{owner=owner,rss=rss,account=account,client=client,state=state}
    UI:show(browser,"ui")
    if not state then browser:refresh() end
    return browser
end

-- The native reader replaces FileManager when a full article opens. Restore
-- only matching stories, leaving other RSS accounts and ordinary books alone.
function News.attachReader(ui)
    local state=saved
    if not state or not ui.rssreader then return end
    saved=nil
    local back=require("rssreader_reader_return")
    if not back.isArticle(ui.document.file) then return end
    local key=back.getArticleStoryKey()
    if not key or not state.seen[key] then return end
    local rss=ui.rssreader
    local original=rss.openAccountList
    local function restore(nextIndex)
        if not back.closeArticle(rss) then return end
        local fm=require("apps/filemanager/filemanager").instance
        if not fm or not fm.readingroom or not fm.rssreader then return end
        fm.readingroom:showHome()
        for _,account in ipairs(fm.rssreader.accounts:getAccounts()) do
            if account.type=="newsblur" then
                local browser=News.show(fm.readingroom,account,state)
                if browser and nextIndex then
                    state.rightPage=math.ceil(nextIndex/browser.pageSize)
                    browser:article(nextIndex,false,true)
                end
                break
            end
        end
    end
    rss.openAccountList=function(instance,opts)
        if opts and opts.force_restore then return restore() end
        return original(instance,opts)
    end
    rss.openAdjacentArticle=function(_,onlyUnread)
        local matched=false
        for i,story in ipairs(state.stories) do
            if matched and (not onlyUnread or utils.isUnread(story)) then return restore(i) end
            if utils.storyUniqueKey(story)==key then matched=true end
        end
        restore()
        notify("End of this page. Use Next for more stories.")
    end
end
return News
