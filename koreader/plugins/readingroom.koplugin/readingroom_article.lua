-- Shared paginated reader for NewsBlur and Instapaper.
local Input = require("ui/widget/container/inputcontainer")
local Html = require("ui/widget/htmlboxwidget")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local UI = require("ui/uimanager")
local Info = require("ui/widget/infomessage")
local BB = require("ffi/blitbuffer")
local Network = require("ui/network/manager")
local Assets = require("rssreader_html_resources")
local Images = require("readingroom_images")
local Fonts = require("readingroom_fonts")
local url = require("socket.url")
local util = require("util")
local job = require("readingroom_job")
local Reader = Input:extend{covers_fullscreen=true}
local black,white,gray,light=BB.COLOR_BLACK,BB.COLOR_WHITE,BB.COLOR_GRAY_4,BB.COLOR_GRAY_B
local setting="readingroom_news_text_size"
local families=Fonts.list()
local spacing={"1.18","1.38","1.62"}
local familySetting="readingroom_news_font_family"
local spacingSetting="readingroom_news_line_spacing"
local boldSetting="readingroom_news_bold"
local extraRows=78*math.floor((#families-1)/3)
local panelHeight=252+extraRows
local barHeight=92
local sequence=0
local css=[[
@page { margin: 0; }
body { margin:0; padding:0; text-align:left; color:#111; }
h1 { font-size:1.46em; line-height:1.13; margin:.24em 0 .4em; }
h2,h3,h4,h5,h6 { font-size:1.12em; line-height:1.24; margin:.9em 0 .3em; }
.source { font:bold .77em sans-serif; color:#222; }
.byline { font: .72em sans-serif; color:#444; padding-bottom:.85em; margin-bottom:1.1em; border-bottom:1px solid #888; }
p { margin:0 0 .72em; }
blockquote { margin:.8em 0 .9em .25em; padding-left:.85em; border-left:3px solid #777; font-style:italic; }
figure { margin:.65em 0; }
img { display:block; margin:.6em auto; max-width:100%; height:auto; }
figcaption,small { font:.8em sans-serif; color:#444; }
pre,code { white-space:pre-wrap; font-size:.88em; }
ul,ol { margin:.5em 0 .8em 1.3em; padding:0; }
li { margin-bottom:.34em; }
]]
local function notice(s) UI:show(Info:new{text=s,timeout=3}) end
local function cleanup(root)
    -- An unused retry directory may never have been created.
    if require("libs/libkoreader-lfs").attributes(root,"mode")=="directory" then
        pcall(Assets.cleanupAssets,root)
    end
end
local function round(n) return math.floor(n+.5) end
local function escape(s)
    return (util.htmlEscape(util.htmlEntitiesToUtf8(tostring(s or ""))))
end
function Reader:init()
    self.dimen=Screen:getSize()
    self.scale=math.min(self.dimen.w/1000,self.dimen.h/880)
    self.w,self.h=self.dimen.w/self.scale,self.dimen.h/self.scale
    self.margin=round(math.min(88,self.w*.047)*self.scale)
    local selected=G_reader_settings:readSetting(familySetting)
    self.family=1
    for i,item in ipairs(families) do
        if item.name==selected then self.family=i end
    end
    self.files,self.roots={},{}
    self.base=Assets.ensureBaseDirectory()
    self.spacing=G_reader_settings:readSetting(spacingSetting)
    if not spacing[self.spacing] then self.spacing=2 end
    self.bold=G_reader_settings:readSetting(boldSetting)==true
    self.font=math.min(43,math.max(23,tonumber(G_reader_settings:readSetting(setting)) or 30))
    self.parts={}
    -- In an aggregate list use the actual feed, never the aggregate ID.
    if self.browser.section=="newsblur" then
        local hash=tostring(self.story.story_hash or self.story.hash or "")
        local feed=self.story.story_feed_id or self.story.feed_id or hash:match("^(%d+):") or self.browser.state.id
        if feed and tostring(feed):match("^%d+$") then
            self.modeKey="readingroom_full_text_"..tostring(feed)
            self.preferFull=G_reader_settings:readSetting(self.modeKey)==true
        end
    end
    self.link=self.story.story_permalink or self.story.permalink
    local t=tonumber(self.story.timestamp)
    if t and t>100000000000 then t=math.floor(t/1000) end
    local author=type(self.story.author)=="string" and self.story.author or ""
    local byline=escape(author)
    if t then byline=byline..(byline~="" and " &nbsp;·&nbsp; " or "")..os.date("%d %B %Y",t) end
    self.header='<div class="source">'..escape(self.publisher)..'</div><h1>'..
        escape(self.story.story_title or self.story.title or "Untitled")..'</h1><div class="byline">'..
        (byline~="" and byline or (self.browser.section=="instapaper" and "Instapaper" or "NewsBlur"))..'</div>'
end

function Reader:layout(mode,font)
    local story=self.story
    if not self.parts[mode] then
        local raw=mode=="full" and story._roomFull or story.story_content or story.content or ""
        local metadata=story._roomImages
        if mode=="full" and story._roomFullImages then metadata=story._roomFullImages end
        self.parts[mode]=Images.prepare(raw,self.link,metadata)
    end
    local part=self.parts[mode]
    local body=Images.render(part,self.files)
    local pictures=part.loaded>0
    if not body:gsub("<[^>]*>",""):find("%S") and not pictures then
        if mode=="full" and part.count==0 then return false end
        body=part.count>0 and "<p>This story contains images only.</p>" or
            self.browser.section=="instapaper" and "<p>Instapaper returned no readable text.</p>" or "<p>No feed text. Tap the document icon for full text.</p>"
    end
    local top=round(34*self.scale)
    local bottom=barHeight+20+(self.options and panelHeight or 0)
    local box=Html:new{dialog=self,dimen=Geom:new{x=0,y=0,w=self.dimen.w-2*self.margin,
        h=self.dimen.h-top-round(bottom*self.scale)}}
    local ok=pcall(function()
        local declarations,family=Fonts.style(families[self.family],self.base)
        if not declarations then
            declarations,family="","serif"
            if not self.warnedFont then
                self.warnedFont=true
                notice("Couldn’t load the selected font. Using the default serif.")
            end
        end
        local style=declarations..css.."body {font-family:"..family..";line-height:"..spacing[self.spacing]..
            ";font-weight:"..(self.bold and "bold" or "normal")..";}"
        if pictures then style=style.."img { max-height:"..math.floor(box.dimen.h*.83).."pt; }" end
        box:setContent(self.header..body,style,round(font*self.scale),false,false,self.base)
        assert(box.page_count>0)
        local old=self.box
        if old then
            local position=self.anchor or (old.page_number-1)/old.page_count
            local page=1+math.floor(position*box.page_count+.5)
            box:setPageNumber(math.min(page,box.page_count))
        elseif story._roomPosition then
            local page=1+math.floor(math.max(0,story._roomPosition)*box.page_count+.001)
            box:setPageNumber(math.min(page,box.page_count))
        end
        box:_render()
    end)
    if not ok then
        pcall(box.free,box)
        if self.box then notice("Couldn’t lay out that version. Keeping this page.") end
        return false
    end
    if self.box then self.box:free() end
    self.top=top
    self.box,self.mode,self.font=box,mode,font
    if UI:isWidgetShown(self) then UI:setDirty(self,"ui") end
    return true
end

function Reader:rememberMode(full)
    self.preferFull=full
    if self.modeKey then G_reader_settings:saveSetting(self.modeKey,full) end
end

function Reader:toggleMode()
    if self.mode=="full" or self.request then
        self.request=nil
        if self:showMode("feed") then self:rememberMode(false) end
    else
        self:fullText()
    end
end

-- The feed stays readable while extraction runs. Do not wake Wi-Fi for
-- a saved preference or let a late result change a newer selection.
function Reader:fullText(automatic)
    if self.mode=="full" or self.request or self.closed then return end
    local story=self.story
    local function show()
        if self:showMode("full") then
            if not automatic then self:rememberMode(true) end
        else
            story._roomFull=nil
            self.parts.full=nil
            self:loadImages()
        end
    end
    if story._roomFull then return show() end
    local hash=story.story_hash or story.hash
    if not hash then
        if not automatic then notice("Full text is unavailable for this story.") end
        return self:loadImages()
    end
    local client=self.browser.client
    local function fetch()
        if self.closed or self.request or self.mode=="full" then return end
        local ticket={}
        self.request=ticket
        UI:setDirty(self,"ui")
        job(function()
            local ok,data=client:authorizedRequest{
                url=client.BASE_URL.."/rss_feeds/original_text?story_hash="..url.escape(tostring(hash)),
                method="GET",follow_redirects=false,redirect=false}
            if not ok or type(data)~="table" or data.failed==true or data.failed==1
                or type(data.original_text)~="string" or not data.original_text:find("%S") then return false end
            return true,{text=data.original_text,secure=data.secure_image_urls,original=data.image_urls}
        end,function(ok,result)
            if self.closed or self.request~=ticket then return end
            self.request=nil
            UI:setDirty(self,"ui")
            if not ok then
                if not automatic then notice("Full text unavailable. Showing the feed.") end
                return self:loadImages()
            end
            story._roomFull=result.text
            if type(result.secure)=="table" or type(result.original)=="table" then
                story._roomFullImages={secure=result.secure,original=result.original}
            end
            self.browser.owner:attempt(show)
        end)
    end
    if automatic then
        if Network.isConnected and not Network:isConnected() then
            self.waitingForNetwork=true
            return
        end
        fetch()
    else
        Network:runWhenConnected(fetch)
    end
end

function Reader:showMode(mode)
    if not self:layout(mode,self.font) then return false end
    self:loadImages()
    return true
end

function Reader:loadImages()
    if self.closed or self.downloading then return end
    local mode=self.mode
    local part=self.parts[mode]
    if part.loaded==part.count then return end
    if Network.isConnected and not Network:isConnected() then return end
    self.base=self.base or Assets.ensureBaseDirectory()
    if not self.base then return end
    local paths={}
    for i=1,2 do
        sequence=sequence+1
        paths[i]=Assets.prepareAssetPaths(self.base,"room_"..os.time().."_"..sequence)
        if not paths[i] then return end
    end
    self.downloading=part
    job(function()
        return Images.download(part,self.files,paths,self.link)
    end,function(ok,files)
        self.downloading=nil
        for _,dir in ipairs(paths) do
            if self.closed or not ok or not next(files) then
                cleanup(dir.assets_root)
            else
                table.insert(self.roots,dir.assets_root)
            end
        end
        if self.closed then return end
        self.browser.owner:attempt(function()
            if ok then
                for src,file in pairs(files) do self.files[src]=file end
            end
            if self.mode~=mode then
                self:showMode(self.mode)
            elseif ok and next(files) then
                self:layout(mode,self.font)
            end
        end)
    end)
end

function Reader:onNetworkConnected()
    if self.closed then return end
    if self.waitingForNetwork then
        self.waitingForNetwork=nil
        if self.preferFull then return self:fullText(true) end
    end
    self:loadImages()
end

function Reader:turn(step)
    local box=self.box
    local page=box.page_number+step
    if page<1 or page>box.page_count then return end
    box:freeBb()
    box:setPageNumber(page)
    self.story._roomPosition=(page-1)/box.page_count
    self.moved=true
    UI:setDirty(self,"partial")
end

function Reader:close()
    if UI:isWidgetShown(self) then UI:close(self,"ui") end
end
function Reader:onCloseWidget()
    self.closed=true
    if self.moved and self.browser.saveProgress then
        self.browser.owner:attempt(function() self.browser:saveProgress(self.story) end)
    end
    if self.box then self.box:free(); self.box=nil end
    for _,root in ipairs(self.roots) do cleanup(root) end
end
function Reader:onSetDimensions() self:close() end
function Reader:toggleOptions()
    local opening=not self.options
    if opening then self.anchor=(self.box.page_number-1)/self.box.page_count end
    self.options=opening
    if not self:layout(self.mode,self.font) then self.options=not opening end
    if not self.options then self.anchor=nil end
end

function Reader:change(field,key,value)
    local old=self[field]
    if old==value then return end
    self[field]=value
    if self:layout(self.mode,self.font) then
        G_reader_settings:saveSetting(key,field=="family" and families[value].name or value)
    else
        self[field]=old
    end
end

-- The article reflows above the type panel. Keep the same reading anchor.
function Reader:drawOptions(text,rect)
    self.controls={}
    local function button(x,y,w,title,selected,fn,face)
        rect(x,y,w,62,selected and black or BB.COLOR_GRAY_E)
        text(title,face or "tfont",23,x+w/2,y+31,w-12,"center",selected and white or black)
        table.insert(self.controls,{x=x,y=y,w=w,fn=fn})
    end
    local left,span=207,(self.w-241)/3
    local function row(title,y,names,field,key,faces)
        text(title,"cfont",24,34,y+31,left-46)
        for i,name in ipairs(names) do
            button(left+(i-1)*span,y,span-6,name,self[field]==i,function()
                self:change(field,key,i)
            end,faces and faces[i])
        end
    end
    local top=self.h-barHeight-panelHeight
    rect(0,top,self.w,2,light)
    text("Typeface","cfont",24,34,top+48,left-46)
    for i,item in ipairs(families) do
        local x=left+((i-1)%3)*span
        local y=top+17+math.floor((i-1)/3)*78
        button(x,y,span-6,item.name,self.family==i,function()
            self:change("family",familySetting,i)
        end,item.face)
    end
    row("Spacing",top+95+extraRows,{"Compact","Normal","Wide"},"spacing",spacingSetting)
    local y=top+173+extraRows
    text("Size","cfont",24,34,y+31,left-46)
    button(left,y,span*.62,"A-",false,function()
        self:change("font",setting,math.max(23,self.font-2))
    end)
    text(tostring(self.font),"tfont",25,left+span*.91,y+31,span*.53,"center")
    button(left+span*1.20,y,span*.62,"A+",false,function()
        self:change("font",setting,math.min(43,self.font+2))
    end)
    button(left+span*2,y,span-6,"Bold",self.bold,function()
        self:change("bold",boldSetting,not self.bold)
    end)
end

-- The footer is the only chrome. Positions also define the touch targets.
local newsBar={list=.07,mode=.21,type=.35,page=.50,prev=.74,next=.925}
local savedBar={list=.07,star=.21,type=.35,page=.50,more=.65,prev=.79,next=.93}

function Reader:barTap(action)
    if action=="list" then return self:close() end
    if self.busy then return end
    if action=="type" then self:toggleOptions()
    elseif action=="mode" then self:toggleMode()
    elseif action=="star" then self.browser:star(self.story,self)
    elseif action=="more" then self.browser:actions(self.story,self)
    elseif action=="prev" then self.browser:adjacent(self,-1)
    elseif action=="next" then self.browser:adjacent(self,1) end
end

function Reader:onGesture(g)
    if not g.pos or self.closed then return true end
    self.browser.owner:attempt(function()
        local x,y=g.pos.x/self.scale,g.pos.y/self.scale
        local footer=y>=self.h-barHeight
        if self.options and not footer then
            if g.ges~="tap" then return end
            for _,button in ipairs(self.controls or {}) do
                if x>=button.x and x<button.x+button.w and y>=button.y and y<button.y+62 then
                    return button.fn()
                end
            end
            if y<self.h-barHeight-panelHeight then self:toggleOptions() end
        elseif footer then
            if g.ges~="tap" then return end
            for action,position in pairs(self.bar) do
                if action~="page" and math.abs(x/self.w-position)<.069 then
                    return self:barTap(action)
                end
            end
        elseif g.ges=="swipe" then
            if g.direction=="west" or g.direction=="north" then self:turn(1)
            elseif g.direction=="east" or g.direction=="south" then self:turn(-1) end
        elseif g.ges=="tap" then
            self:turn(x<self.w*.36 and -1 or 1)
        end
    end)
    return true
end

function Reader:draw(bb)
    local text,rect,icon=self.painter(bb,self.scale,nil,self.browser.owner.path)
    local w,h,box=self.w,self.h,self.box
    rect(0,0,w,h,white)
    box:paintTo(bb,self.margin,self.top)
    if self.options then self:drawOptions(text,rect) end
    local bar,cy=self.bar,h-barHeight/2
    rect(0,h-barHeight,w,2,light)
    icon("contents",w*bar.list,cy,41)
    if bar.mode then
        icon(self.mode=="full" and "article.fill" or "article",w*bar.mode,cy,42)
        if self.request then icon("more",w*bar.mode,cy+31,23) end
    else
        icon(tonumber(self.story.bookmark.starred)==1 and "star.full" or "star.empty",w*bar.star,cy,41)
        icon("more",w*bar.more,cy,40)
    end
    icon("text",w*bar.type,cy,45)
    if self.options then rect(w*bar.type-30,h-barHeight,60,5,black) end
    text(box.page_number.." / "..box.page_count,"cfont",24,w*bar.page,cy,w*.152,"center",gray)
    local s=self.browser.state
    icon("chevron.first",w*bar.prev,cy,41,self.index<=1 or self.busy~=nil)
    icon("chevron.last",w*bar.next,cy,41,(self.index>=#s.stories and not s.more) or self.busy~=nil)
    if self.busy then icon("more",w*bar.page,cy+31,23) end
end

function Reader:paintTo(bb)
    if not pcall(self.draw,self,bb) then
        UI:nextTick(function()
            self:close()
            notice("Couldn’t display this article.")
        end)
    end
end

function Reader.open(browser,story,publisher,painter,index,previous)
    local view=Reader:new{index=index,browser=browser,story=story,publisher=publisher,painter=painter}
    view.bar=browser.section=="instapaper" and savedBar or newsBar
    local cached=view.preferFull and story._roomFull and view:layout("full",view.font)
    if not cached and not view:layout("feed",view.font) then return false end
    if previous then previous:close() end
    UI:show(view,"ui")
    UI:nextTick(function()
        if view.closed then return end
        browser.owner:attempt(function()
            if view.preferFull and not cached then view:fullText(true)
            else view:loadImages() end
        end)
    end)
    return true
end
return Reader
