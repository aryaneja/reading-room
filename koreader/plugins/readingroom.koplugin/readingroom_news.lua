-- NewsBlur browser and per-session list cache. Accounts stay in RSS Reader.
local runJob = require("readingroom_job")
local Images = require("readingroom_images")
local View=require("readingroom_ui")
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local Info=require("ui/widget/infomessage")
local Builder = require("rssreader_menu")
local utils = require("rssreader_menu_utils")
local sync = require("rssreader_offline_sync")
local logger = require("logger")

local Request=require("readingroom_news_request")
local Queue=require("readingroom_queue")
local Offline=require("readingroom_offline")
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
                    if data.active==false or tonumber(data.active)==0 then count=0 end
                    feeds[id] = {id=id,title=clean(node.title or id),count=count,site=data.feed_link}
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

-- Use the same tie-break on startup, after a scan and when changing filters.
local function sortStories(stories,id)
    local oldest=G_reader_settings:readSetting("readingroom_oldest_"..id)
    table.sort(stories,function(a,b)
        local x,y=tonumber(a.timestamp) or 0,tonumber(b.timestamp) or 0
        if x==y then return tostring(a.story_hash)<tostring(b.story_hash) end
        if oldest then return x<y end
        return x>y
    end)
end

-- Rebuild an immediately usable publisher list from the offline index.
-- Text stays in separate files until the corresponding headline is tapped.
local function downloaded(owner,verifiedOnly)
    local ticket=owner.downloads and owner.downloads.newsblur
    local snapshot,file
    if ticket and ticket.previous and Offline.account(owner,"newsblur")==ticket.client then
        snapshot,file=ticket.previous,ticket.file
    else
        snapshot,file=Offline.snapshot(owner,"newsblur")
    end
    if not snapshot or (#snapshot.stories==0 and not verifiedOnly) then return end
    local all={id=aggregate,title="All unread",count=0}
    local s={cache={},updated=0,roots={},feeds={[aggregate]=all},stories={},leftPage=1,rightPage=1,
        collapsed={},filter="unread",id=aggregate,apiPage=1,file=file,more=false}
    local pending={}
    for _,entry in ipairs(Queue.pending(owner,"newsblur")) do pending[entry.id]=entry end
    for _,item in ipairs(snapshot.stories) do
        local id=item.feed or item.id:match("^(%d+):")
        -- Older publisher scans could include read items. Keep the offline
        -- copies available, but only merge checked rows into the live list.
        if (not verifiedOnly or snapshot.filtered or item.checked)
            and id and id~="" and (not pending[item.id] or pending[item.id].unread) then
            local node=s.feeds[id]
            if not node then
                node={id=id,title=item.source or id,count=0}
                s.feeds[id]=node
                table.insert(s.roots,node)
            end
            node.count=node.count+1
            all.count=all.count+1
            local story={story_hash=item.id,story_feed_id=id,story_title=item.story_title,story_permalink=item.story_permalink,
                timestamp=item.timestamp,author=item.author,_roomImages=item._roomImages,word_count=item.word_count,_roomUnread=true,download=item}
            utils.setStoryReadState(story,false)
            table.insert(s.stories,story)
        end
    end
    if verifiedOnly then
        s.complete=snapshot.filtered and snapshot.updated~=nil
        return s
    end
    if #s.stories==0 then return end
    local tree=Offline.publisherTree(owner) or snapshot.tree
    if tree then
        local assigned={}
        local function rebuild(nodes)
            local rows={}
            for _,node in ipairs(nodes) do
                if node.folder then
                    local children=rebuild(node.children)
                    if #children>0 then rows[#rows+1]={title=node.title,folder=node.folder,children=children} end
                elseif s.feeds[node.id] then
                    if node.title and node.title~="" then s.feeds[node.id].title=node.title end
                    s.feeds[node.id].site=node.site
                    assigned[node.id]=true
                    rows[#rows+1]=s.feeds[node.id]
                end
            end
            return rows
        end
        local rows=rebuild(tree)
        for _,node in ipairs(s.roots) do if not assigned[node.id] then rows[#rows+1]=node end end
        s.roots=rows
    end
    sortStories(s.stories,aggregate)
    s.downloads=s.stories
    return s
end

-- Keep folder identities distinct even when the same name occurs twice.
local function folders(s)
    local function visit(nodes)
        local ids={}
        for _,node in ipairs(nodes) do
            if node.folder then
                node.id="folder:"..node.folder
                node.publishers=visit(node.children)
                node.count=0
                for id in pairs(node.publishers) do
                    node.count=node.count+s.feeds[id].count
                    ids[id]=true
                end
                s.feeds[node.id]=node
            else ids[node.id]=true end
        end
        return ids
    end
    visit(s.roots)
end

function Browser:visibleSources()
    local s = self.state
    folders(s)
    local rows = { {node=s.feeds[aggregate],depth=0} }
    local pinned={}
    for id,node in pairs(s.feeds) do
        if id:match("^%d+$") and G_reader_settings:readSetting("readingroom_pin_"..id)
            and (not self.unreadSources or node.count>0) then pinned[#pinned+1]=node end
    end
    table.sort(pinned,function(a,b)return a.title<b.title end)
    for _,node in ipairs(pinned) do rows[#rows+1]={node=node,depth=0,pin=true} end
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
    if s.incoming then update(s.incoming) end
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

function Browser:refresh()
    local function reload()
        View.connected(function()
            if UI:isWidgetShown(self) then self:refreshData(true) end
        end)
    end
    if sync.shouldSyncBeforeOpen(self.account.name) then
        View.connected(function() sync.autoSync(self.builder,{account=self.account.name,on_done=reload}) end)
    else
        reload()
    end
end

-- Build a separate list. Background work must never reorder the rows that
-- the reader can tap, including when a progress repaint hits this widget.
local function combined(browser,s,live,finished)
    local saved=downloaded(browser.owner,true)
    local list={stories={},seen={},file=saved and saved.file}
    local group=s.feeds[s.id] and s.feeds[s.id].publishers
    local function add(story)
        utils.appendUniqueStory(list.stories,list.seen,story)
    end
    if not (finished and saved and saved.complete and s.filter=="unread") then
        for _,story in ipairs(live) do if not story.download then add(story) end end
    end
    if saved then
        for _,story in ipairs(saved.stories) do
            if s.id==aggregate or (group and group[story.story_feed_id]) then add(story) end
        end
    end
    sortStories(list.stories,s.id)
    return list
end

local function applyList(s,list)
    s.stories,s.seen,s.file=list.stories,list.seen,list.file
    s.rightPage,s.incoming,s.adjustPage=1,nil,nil
    if s.id==aggregate and s.filter=="unread" and list.file then
        local count=0
        for _,story in ipairs(s.stories) do
            if utils.isUnread(story) then count=count+1 end
        end
        s.feeds[aggregate].count=count
    end
end

local function offer(s,list)
    if #s.stories==0 then
        applyList(s,list)
        return
    end
    local prior={}
    for _,story in ipairs(s.stories) do
        local key=utils.storyUniqueKey(story)
        if key then prior[key]=story end
    end
    local changed=#s.stories~=#list.stories
    for i,story in ipairs(list.stories) do
        local old=prior[utils.storyUniqueKey(story)]
        if not old then list.new=true
        elseif old._roomUnread~=nil then
            story._roomUnread=old._roomUnread
            utils.setStoryReadState(story,not old._roomUnread)
        end
        if not old or old~=s.stories[i] then changed=true end
    end
    s.incoming=changed and list or nil
end

function Browser:onDownloadsReady()
    local s=self.state
    if not s then return end
    for i=#s.cache,1,-1 do
        if s.cache[i].limited then table.remove(s.cache,i) end
    end
    if not s.limited or s.revision==self.client._roomRevision then return end
    s.revision=self.client._roomRevision
    local empty,previous=#s.stories==0,s.incoming
    offer(s,combined(self,s,s.stories,true))
    if UI:getTopmostVisibleWidget()~=self or self.options then return end
    if empty then self:invalidate()
    elseif previous or s.incoming then
        local y=math.floor(80*self.scale)
        UI:setDirty(self,"ui",require("ui/geometry"):new{x=0,y=y,w=self.dimen.w,h=math.ceil(self.start*self.scale)-y})
    end
end

-- Keep the eight most recent publisher/filter combinations. Never put
-- the session, article text, or unread history on disk.
local function remember(s)
    if s.incoming or not s.apiPage or s.apiPage<1 then return end
    local entry={id=s.id,filter=s.filter,stories=s.stories,seen=s.seen,apiPage=s.apiPage,
        rightPage=s.rightPage,more=s.more,batchSize=s.batchSize,adjustPage=s.adjustPage,limited=s.limited,
        revision=s.revision}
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
    if s.downloads then
        s.incoming=nil
        s.stories,s.id,s.filter,s.rightPage={},id,filter,1
        for _,story in ipairs(s.downloads) do
            local group=s.feeds[id].publishers
            if (id==aggregate or story.story_feed_id==id or (group and group[story.story_feed_id])) and (filter=="all" or story._roomUnread) then
                table.insert(s.stories,story)
            end
        end
        sortStories(s.stories,id)
        return self:invalidate()
    end
    remember(s)
    self.ticket=(self.ticket or 0)+1
    self.queued,self.waitingReader=nil,nil
    s.batchSize,s.adjustPage,s.limited,s.incoming,s.revision=nil,nil,nil,nil,nil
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
    local publishers=s.feeds[id] and s.feeds[id].publishers
    local oldest=G_reader_settings:readSetting("readingroom_oldest_"..id)
    if publishers then id=aggregate end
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
        Request.read(self.client,"stories",function()
            return Images.fetchStories(self.client,id,{read_filter=filter,page=page,publishers=publishers,oldest=oldest})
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
                    return notify(Request.message(result))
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
                            utils.setStoryReadState(story,not self.marking[utils.storyUniqueKey(story)].target)
                        end
                        story._roomUnread=utils.isUnread(story)
                    end
                end
                if result.limited then
                    s.limited,s.revision=true,self.client._roomRevision
                    applyList(s,combined(self,s,s.stories))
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
                        self:article(waiting.index+1,false,waiting)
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
    View.connected(function()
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

function Browser:sourceMenu(node)
    local id=node.id
    local rows={}
    local function option(key,on,off,after)
        key="readingroom_"..key.."_"..id
        local enabled=G_reader_settings:readSetting(key)==true
        rows[#rows+1]={enabled and on or off,function()
            G_reader_settings:saveSetting(key,not enabled)
            if after then after() end
        end}
    end
    if node.folder then
        rows[#rows+1]={"Read folder",function()self:loadFeed(id,node.count>0 and "unread" or "all")end}
    elseif id~=aggregate then
        option("pin","Unpin publisher","Pin publisher",function()
            self:visibleSources()
            self.state.leftPage=1
            self:invalidate()
        end)
        option("full_text","Use feed text","Prefer full text")
        option("link_blog","Use ordinary headlines","Treat as link blog")
        option("linked_download","Stop saving linked pages","Download linked pages",function()
            self.owner:scheduleDownloads(true)
        end)
    end
    option("oldest","Newest first","Oldest first",function()
        local s=self.state
        s.cache={}
        local filter=s.id==id and s.filter or (node.count>0 and "unread" or "all")
        if s.downloads then
            s.filter=nil
        else
            s.apiPage=0
            self.pending=nil
        end
        self:loadFeed(id,filter)
    end)
    if id~=aggregate and not node.folder then
        rows[#rows+1]={"Mark publisher as read…",function()
            self.owner:choices("Mark all of "..node.title.." as read?",{{"Cancel"},{"Mark all as read",function()
                if Queue.offline() or #Queue.pending(self.owner,"newsblur")>0 then return notify("Connect and sync first.") end
                runJob(function()
                    local ok,data=self.client:markFeedAsRead(id)
                    return ok and not (type(data)=="table" and tonumber(data.code)==-1)
                end,function(ok)
                    if not ok then return notify("Couldn’t mark publisher as read.") end
                    self.client._roomState=nil
                    if UI:isWidgetShown(self) then self:refresh();self.owner:scheduleDownloads(true) end
                end)
            end}})
        end}
    end
    self.owner:choices(node.title,rows)
end

function Browser:select(node, filter)
    local s = self.state
    if node.folder and not filter then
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

-- Serialize changes per story. An immediate "unread" tap must win over
-- the background read started when the article was opened.
function Browser:setUnread(story,unread)
    local id=story.story_feed_id or story.feed_id or self.state.id
    local key=utils.storyUniqueKey(story)
    if not key or not id or id==aggregate or utils.isUnread(story)==unread then return end
    if Queue.offline() or #Queue.pending(self.owner,"newsblur")>0 then
        if Offline.account(self.owner,"newsblur")~=self.client or not Queue.add(self.owner,"newsblur",
            {kind="read",feed=id,id=story.story_hash or key,unread=unread}) then
            return notify("Couldn’t store the change. Check available space.")
        end
        utils.setStoryReadState(story,not unread)
        return self:readChanged(story)
    end
    self.marking=self.marking or {}
    local pending=self.marking[key]
    utils.setStoryReadState(story,not unread)
    self:readChanged(story)
    if pending then pending.target=unread; pending.story=story; return end
    pending={target=unread,story=story,confirmed=not unread}
    self.marking[key]=pending
    local function send()
        local target=pending.target
        local item=pending.story
        runJob(function()
            local ok,result
            if target then ok,result=self.client:markStoryAsUnread(id,item)
            else ok,result=self.client:markStoryAsRead(id,item) end
            return ok and not (type(result)=="table" and tonumber(result.code)==-1)
        end,function(ok)
            if ok then pending.confirmed=target end
            if target~=pending.target and pending.target~=pending.confirmed then return send() end
            self.marking[key]=nil
            if pending.target~=pending.confirmed then
                utils.setStoryReadState(pending.story,not pending.confirmed)
                self:readChanged(pending.story)
                if UI:isWidgetShown(self) then notify("NewsBlur couldn’t sync the read status.") end
            end
        end)
    end
    send()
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
        self:article(target,false,reader)
    elseif step>0 and s.more then
        if self.pending then self:waitForNext(reader)
        else self:fetchBatch(nil,reader) end
    end
end

function Browser:article(i, hold, previous)
    local s = self.state
    local stories = s.stories
    local story = stories[i]
    if not story then return end
    if hold then
        local unread=utils.isUnread(story)
        self.owner:choices(story.story_title,{
            {"Read",function() self:article(i) end},
            {unread and "Mark as read" or "Mark as unread",function()
                self:setUnread(story,not unread)
            end},
            {"Save to Instapaper",function()
                local link=story.story_permalink or story.permalink
                require("readingroom_links").menu({browser=self,link=link},link,"save")
            end},
        })
    else
        local feed=s.feeds[tostring(story.story_feed_id or story.feed_id or s.id)]
        if story.download then
            local body=require("readingroom_store").body(s.file,story.download)
            if not body then return notify("Missing text. Refresh your downloads.") end
            story.story_content=body
        end
        local ok,opened=pcall(function()
            return require("readingroom_article").open(self,story,
                feed and feed.title or story.feed_title or "NewsBlur",View.painter,i,previous)
        end)
        if story.download then story.story_content=nil end
        if ok and opened then
            s.rightPage=math.ceil(i/self.pageSize)
            self:setUnread(story,false)
            self.owner:remember(self,story,i)
        else
            notify("Couldn’t open that story.")
        end
    end
end

function Browser:draw(bb)
    local text,rect,icon=self:header(bb)
    local w,h,col=self.w,self.h,self.split
    local s=self.state
    local start=self.start
    if not s then
        text(self.loading or "Refresh to load publishers.","cfont",31,w/2,h/2,w-80,"center",gray)
        return
    end
    rect(col,80,2,h-80,black)
    rect(0,start-2,w,2,black)
    text("Publishers","NotoSans-Bold.ttf",23,16,112,col-182)
    local function filters(right,unread,select)
        local function option(label,value,left,width)
            local active=unread==value
            text(label,active and "tfont" or "cfont",20,left+width/2,112,width-10,"center",active and black or gray)
            if active then rect(left+10,141,width-20,5,black) end
            self:hit(left,80,width,66,function() if not active then select(value) end end)
        end
        option("Unread",true,right-164,100)
        option("All",false,right-64,64)
    end
    filters(col,self.unreadSources,function(unread)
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
    if self.unreadSources and #self.rows==1 then
        text("No unread publishers","cfont",21,col/2,start+130,col-28,"center",gray)
    end
    local x=col+22
    local area=w-x-24
    filters(w,s.filter=="unread",function(unread)
        if s.id then self:select(s.feeds[s.id],unread and "unread" or "all") end
    end)
    local status=self.loading or self.pending or (s.failed and "Retry")
    local title=s.id and s.feeds[s.id].title or ""
    if s.id==aggregate then title=s.filter=="all" and "All stories" or "All unread" end
    local ready=not status and s.incoming
    text(status or title,status and "cfont" or "NotoSans-Bold.ttf",23,x,112,area-(ready and 336 or 158),nil,status and gray or black)
    if ready then
        local left=w-348
        local label=ready.new and "↑ New stories" or "Update list"
        rect(left+4,92,163,42,black)
        text(label,"tfont",20,left+85,113,155,"center",white)
        self:hit(left,80,177,66,function()
            if s.incoming then
                applyList(s,s.incoming)
                self:visibleSources()
                self:invalidate()
            end
        end,false,label)
    end
    if s.failed and not self.pending then self:hit(col,80,190,66,function() self:fetchBatch(s.apiPage>0 and s.rightPage or nil) end) end

    local leftH=self.body/self.sourceSize
    for row=1,self.sourceSize do
        local item=self.rows[(s.leftPage-1)*self.sourceSize+row]
        if not item then break end
        local node=item.node
        local top=start+(row-1)*leftH
        local cy=top+leftH/2
        local indent=19+math.min(2,item.depth)*12
        if node.folder then
            rect(0,top,col,leftH,s.id==node.id and light or BB.COLOR_GRAY_E)
            rect(indent,cy-1,21,3,black)
            if s.collapsed[node.folder] then rect(indent+9,cy-10,3,21,black) end
            text(node.title,"tfont",21,indent+32,cy,col-indent-52,nil,black,true)
        else
            local selected=node.id==s.id
            if selected then rect(0,top,col,leftH,black) end
            local count=node.count>999 and "999+" or tostring(node.count)
            local badge=node.count>0 and #count*15+26 or 5
            local title=node.id==aggregate and s.id==aggregate and s.filter=="all" and "All stories" or node.title
            if item.pin then title="★ "..title end
            text(title,selected and "tfont" or "cfont",22,indent,cy,col-indent-badge-10,nil,selected and white or black,true)
            if node.count>0 then text(count,"tfont",19,col-14,cy,badge-10,"right",selected and white or gray) end
            if not selected then rect(0,top+leftH-1,col,1,light) end
        end
        self:hit(0,top,col,leftH,function(held)
            if held then self:sourceMenu(node) else self:select(node) end
        end,true)
    end

    if #s.stories==0 then
        local message=self.pending and "" or not s.id and "No subscriptions" or s.failed and "Unable to load stories"
            or s.filter=="unread" and "You’re caught up" or "No stories here"
        text(message,"NotoSans-Regular.ttf",34,x+area/2,h/2,area,"center")
    end
    for row=1,self.pageSize do
        local idx=(s.rightPage-1)*self.pageSize+row
        local story=s.stories[idx]
        if not story then break end
        local unread=utils.isUnread(story)
        local feed=s.feeds[tostring(story.story_feed_id or story.feed_id or s.id)]
        local source=feed and feed.title or story.feed_title or s.feeds[s.id].title
        local title=utils.replaceRightSingleQuoteEntities(story.story_title or story.title or "Untitled story")
        story.site=feed and feed.site
        self:headline(text,rect,row,idx,source,title,story,unread)
    end
    self:footer(text,rect,icon,s.leftPage,self.sourcePages,s.rightPage,s.more or s.rightPage*self.pageSize<#s.stories)
end

function Browser:paintTo(bb)
    local ok,err=pcall(self.paint,self,bb)
    if not ok then
        logger.warn("Reading Room: news layout failed",err)
        UI:nextTick(function()
            self:close()
            notify("NewsBlur unavailable.")
        end)
    end
end

-- Keep the current list until both the tree and the first page are ready.
function Browser:refreshData(manual)
    local old=self.state
    if not manual and (not old or not old.downloads) then return end
    if self.updating then
        if manual then self.loading="Updating publishers…";self:invalidate() end
        return
    end
    local id,filter,page=old and old.id,old and old.filter,old and old.rightPage
    self.updating=true
    if manual then self.loading="Updating publishers…";self:invalidate() end
    Request.read(self.client,"refresh",function()
        local ok,tree=self.client:buildTree(true)
        if not ok then return false,tree,"publishers" end
        local subscriptions=self.client.subscriptions_cache
        if subscriptions and subscriptions.authenticated==false then return false,"signed out","publishers" end
        if subscriptions and type(subscriptions.feeds)~="table" then return false,"parse","publishers" end
        local roots,feeds,order=indexTree(tree)
        folders({roots=roots,feeds=feeds})
        local first=feeds[id]
        if not first or (self.unreadSources and first.count==0 and id~=aggregate) then
            first=nil
            for _,feed in ipairs(order) do
                if feed.count>0 then first=feed;break end
            end
            first=first or (self.unreadSources and order[1] and feeds[aggregate]) or order[1]
        end
        local data={roots=roots,feeds=feeds,result={stories={}}}
        if not first then return true,data end
        data.id=first.id
        data.filter=(id==first.id and filter) or ((first.count>0 or self.unreadSources) and "unread" or "all")
        local target=first.id
        if first.publishers or target==aggregate then
            target=data.filter=="all" and "__newsblur_all_feeds__" or aggregate
        end
        local success,result=Images.fetchStories(self.client,target,{page=1,read_filter=data.filter,
            publishers=first.publishers,oldest=G_reader_settings:readSetting("readingroom_oldest_"..first.id)})
        if not success or not result then return false,result,"headlines" end
        data.result=result
        return true,data
    end,function(ok,data)
        local showError=self.loading~=nil
        self.updating,self.loading=nil,nil
        if not UI:isWidgetShown(self) then return end
        if not ok then
            self:invalidate()
            if showError then notify(Request.message(data)) end
            return
        end
        Offline.savePublishers(self.owner,self.client,data.roots)
        local retain=old and data.result.limited and old.id==data.id and old.filter==data.filter and #old.stories>0
        if self.state~=old or (old and (old.id~=id or old.filter~=filter))
            or (old and not retain and (old.rightPage~=page or UI:getTopmostVisibleWidget()~=self)) then
            if showError then self:invalidate() end
            return
        end
        local s={cache={},updated=os.time(),roots=data.roots,feeds=data.feeds,stories={},seen={},
            leftPage=1,rightPage=1,collapsed=old and old.collapsed or {},id=data.id,filter=data.filter,apiPage=1}
        local function relink(nodes)
            for i,node in ipairs(nodes) do
                if node.folder then relink(node.children) else nodes[i]=s.feeds[node.id] end
            end
        end
        relink(s.roots)
        for _,story in ipairs(data.result.stories or {}) do
            if utils.appendUniqueStory(s.stories,s.seen,story) then
                utils.normalizeStoryLink(story)
                story._roomUnread=utils.isUnread(story)
            end
        end
        if data.result.limited then
            s.limited,s.revision=true,self.client._roomRevision
            if retain then
                local preview=s.stories
                s.stories,s.seen,s.file=old.stories,old.seen,old.file
                s.rightPage,s.incoming=old.rightPage,old.incoming
                if s.id==aggregate then s.feeds[aggregate].count=old.feeds[aggregate].count end
                local scan=self.owner.downloads and self.owner.downloads.newsblur
                if not (scan and scan.previous) and not self.owner.scheduledSync then
                    offer(s,combined(self,s,preview))
                end
            else
                applyList(s,combined(self,s,s.stories))
            end
        end
        s.batchSize=#s.stories
        s.more=s.batchSize>0 and data.result.more_stories~=false and data.result.more_stories~=0
        self.pending=nil
        self.state,self.client._roomState=s,s
        if retain then
            s.leftPage=old.leftPage
            self:visibleSources()
            if UI:getTopmostVisibleWidget()==self then
                local geom=require("ui/geometry")
                UI:setDirty(self,"ui",geom:new{x=0,y=0,w=math.ceil(self.split*self.scale),h=self.dimen.h})
                UI:setDirty(self,"ui",geom:new{x=0,y=0,w=self.dimen.w,h=math.ceil(self.start*self.scale)})
            end
        else
            self:revealSelection()
            self:invalidate()
        end
    end)
end

function Browser:onNetworkDisconnected()
    if UI:getTopmostVisibleWidget()~=self or (self.state and self.state.downloads) then return end
    local saved=downloaded(self.owner)
    if not saved then return end
    local previous=self.state
    local id=previous and previous.id
    if id==aggregate and previous.filter=="unread" and previous.file==saved.file then
        saved.stories,saved.rightPage=previous.stories,previous.rightPage
        saved.feeds[aggregate].count=previous.feeds[aggregate].count
        offer(saved,{stories=saved.downloads,file=saved.file})
    end
    self.state,self.client._roomState=saved,saved
    self.pending=nil
    if id and saved.feeds[id] then self:loadFeed(id,"unread") end
    self:revealSelection()
    self:invalidate()
end

function Browser:onNetworkConnected()
    if #Queue.pending(self.owner,"newsblur")==0 then self:refreshData(false) end
end

function News.show(owner,account,state)
    local rss=owner.ui.rssreader
    local client,err=rss.accounts:getNewsBlurClient(account)
    if not client then return notify(err or "NewsBlur account unavailable") end
    local prior=client._roomState
    if not state and prior and os.time()-prior.updated<600 and prior.apiPage and prior.apiPage>0
        and not sync.shouldSyncBeforeOpen(account.name) then state=prior end
    if not state or (Queue.offline() and not state.downloads) then state=downloaded(owner) or state end
    local browser=Browser:new{owner=owner,rss=rss,account=account,client=client,state=state}
    UI:show(browser,"ui")
    if state and state.limited then browser:onDownloadsReady() end
    if not state then browser:refresh()
    elseif state.downloads then
        client._roomState=state
        if not Queue.offline() then browser:onNetworkConnected() end
    end
    return browser
end

return News
