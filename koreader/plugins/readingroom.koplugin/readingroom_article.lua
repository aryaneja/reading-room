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

function Reader:layout(mode,pictures,font)
    local story=self.story
    if not self.parts[mode] then
        local raw=mode=="full" and story._roomFull or story.story_content or story.content or ""
        local metadata=story._roomImages
        if mode=="full" and story._roomFullImages then metadata=story._roomFullImages end
        self.parts[mode]=Images.prepare(raw,self.link,metadata)
    end
    local part=self.parts[mode]
    local body=Images.render(part,self.files,pictures)
    pictures=pictures and part.loaded>0
    if not body:gsub("<[^>]*>",""):find("%S") and not pictures then
        body=part.count>0 and "<p>This story contains images only.</p>" or
            self.browser.section=="instapaper" and "<p>Instapaper returned no readable text.</p>" or "<p>No article text here. Try Full text.</p>"
    end
    local top=round((114+(self.options and panelHeight or 0))*self.scale)
    local box=Html:new{dialog=self,dimen=Geom:new{x=0,y=0,w=self.dimen.w-2*self.margin,
        h=self.dimen.h-top-round(96*self.scale)}}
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
        if old and self.mode==mode then
            local position=self.anchor or (old.page_number-1)/old.page_count
            local page=1+math.floor(position*box.page_count+.5)
            box:setPageNumber(math.min(page,box.page_count))
        elseif not old and story._roomPosition then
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
    if pictures then part.hidden=nil end
    self.top=top
    self.box,self.mode,self.pictures,self.font=box,mode,pictures,font
    story._roomMode=mode
    if UI:isWidgetShown(self) then UI:setDirty(self,"ui") end
    return true
end

function Reader:fullText()
    if self.mode=="full" then return end
    local story=self.story
    if story._roomFull then return self:showMode("full") end
    local hash=story.story_hash or story.hash
    if not hash then return notice("NewsBlur has no full-text reference for this story.") end
    local client=self.browser.client
    Network:runWhenConnected(function()
        if self.closed or self.busy then return end
        self.busy="Getting full text…"
        UI:setDirty(self,"ui")
        job(function()
            local ok,data=client:authorizedRequest{
                url=client.BASE_URL.."/rss_feeds/original_text?story_hash="..url.escape(tostring(hash)),
                method="GET",follow_redirects=false,redirect=false}
            if not ok or type(data)~="table" or data.failed==true or data.failed==1
                or type(data.original_text)~="string" or not data.original_text:find("%S") then return false end
            return true,{text=data.original_text,secure=data.secure_image_urls,original=data.image_urls}
        end,function(ok,result)
            if ok then
                story._roomFull=result.text
                if type(result.secure)=="table" or type(result.original)=="table" then
                    story._roomFullImages={secure=result.secure,original=result.original}
                end
            end
            if self.closed then return end
            self.busy=nil
            UI:setDirty(self,"ui")
            if not ok then return notice("NewsBlur couldn’t retrieve the full article. The feed version is still here.") end
            self.browser.owner:attempt(function() self:showMode("full") end)
        end)
    end)
end

-- Feed and full text share downloaded files. Only the active article can
-- repaint, even if a slow request finishes after switching stories.
function Reader:showMode(mode)
    if self:layout(mode,true,self.font) then self:loadImages() end
end

function Reader:loadImages(manual)
    if self.closed or self.downloading then return end
    local mode=self.mode
    local part=self.parts[mode]
    if part.hidden or part.loaded==part.count then return end
    if not manual and Network.isConnected and not Network:isConnected() then
        return
    end
    if not self.base then
        self.base=Assets.ensureBaseDirectory()
        if not self.base then
            if manual then notice("Can’t open the image cache.") end
            return
        end
    end
    local paths={}
    for i=1,2 do
        sequence=sequence+1
        paths[i]=Assets.prepareAssetPaths(self.base,"room_"..os.time().."_"..sequence)
        if not paths[i] then return end
    end
    self.downloading=part
    UI:setDirty(self,"ui")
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
            elseif not part.hidden and ok and next(files) then
                self:layout(mode,true,self.font)
            end
            UI:setDirty(self,"ui")
            if manual and self.mode==mode and part.loaded<part.count then
                notice("Some images are unavailable. Tap Retry to try again.")
            end
        end)
    end)
end

function Reader:onNetworkConnected()
    local part=self.parts[self.mode]
    if not self.closed and part and part.loaded<part.count then self:loadImages() end
end

function Reader:images()
    local part=self.parts[self.mode]
    if part.count==0 then return notice("No linked images in this version.") end
    if self.downloading then return notice("Images are downloading in the background.") end
    if part.loaded<part.count then
        Network:runWhenConnected(function() self:loadImages(true) end)
    elseif self:layout(self.mode,not self.pictures,self.font) then
        part.hidden=not self.pictures
    end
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
    if not self:layout(self.mode,self.pictures,self.font) then self.options=not opening end
    if not self.options then self.anchor=nil end
end

function Reader:change(field,key,value)
    local old=self[field]
    if old==value then return end
    self[field]=value
    if self:layout(self.mode,self.pictures,self.font) then
        G_reader_settings:saveSetting(key,field=="family" and families[value].name or value)
    else
        self[field]=old
    end
end

-- Controls share a hit map with the drawing code. Reflow the story below
-- the panel so the selected type and spacing are visible immediately.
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
    text("Typeface","cfont",24,34,140,left-46)
    for i,item in ipairs(families) do
        local x=left+((i-1)%3)*span
        local y=109+math.floor((i-1)/3)*78
        button(x,y,span-6,item.name,self.family==i,function()
            self:change("family",familySetting,i)
        end,item.face)
    end
    row("Spacing",187+extraRows,{"Compact","Normal","Wide"},"spacing",spacingSetting)
    local y=265+extraRows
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
    rect(0,90+panelHeight,self.w,2,black)
end

function Reader:onGesture(g)
    if not g.pos or self.closed then return true end
    self.browser.owner:attempt(function()
        local x,y=g.pos.x/self.scale,g.pos.y/self.scale
        if self.options then
            if g.ges~="tap" then return end
            for _,button in ipairs(self.controls or {}) do
                if x>=button.x and x<button.x+button.w and y>=button.y and y<button.y+62 then
                    return button.fn()
                end
            end
            if y>92 and y<=92+panelHeight then return end
            self:toggleOptions()
            if self.options or (y<=92 and x>=self.w-195) or (y>92 and y<self.h-76) then return end
        end
        if g.ges=="swipe" then
            if g.direction=="west" or g.direction=="north" then self:turn(1)
            elseif g.direction=="east" or g.direction=="south" then self:turn(-1) end
        elseif g.ges=="tap" then
            if y>=self.h-76 then
                if x<self.w*.29 then return self.browser:adjacent(self,-1) end
                if x>self.w*.71 then return self.browser:adjacent(self,1) end
                return self:turn(x<self.w/2 and -1 or 1)
            end
            if y>92 then return self:turn(x<self.w*.36 and -1 or 1) end
            if x<205 then return self:close() end
            if self.busy then return end
            if x>=self.w-195 then self:toggleOptions()
            elseif x>=self.w-422 then self:images()
            elseif self.browser.section=="instapaper" then
                if x>=self.w*.4-19 then self.browser:actions(self.story,self)
                else self.browser:star(self) end
            elseif x>=self.w*.4-19 then self:fullText()
            elseif self.mode~="feed" then self:showMode("feed") end
        end
    end)
    return true
end

function Reader:draw(bb)
    local text,rect,icon=self.painter(bb,self.scale)
    local w,h,box=self.w,self.h,self.box
    rect(0,0,w,h,white)
    icon("chevron.left",39,45,46)
    text("Stories","tfont",25,71,45,129)
    rect(201,23,2,44,light)
    local function tab(mode,label,x,width)
        local active=self.mode==mode
        text(label,active and "tfont" or "cfont",25,x,45,width,"center",active and black or gray)
        if active then rect(x-width/2,84,width,6,black) end
    end
    if self.browser.section=="instapaper" then
        local starred=tonumber(self.story.bookmark.starred)==1
        text(starred and "Starred" or "Star","tfont",25,w*.4-94,45,145,"center",starred and gray or black)
        text("More","tfont",25,w*.4+70,45,152,"center")
    else
        tab("feed","Feed",w*.4-94,112)
        tab("full","Full text",w*.4+70,152)
    end
    local part=self.parts[self.mode]
    local n=part.count
    local label=n==0 and "Images" or part.loaded==n and "Images "..n
        or self.downloading and "Loading…" or "Retry "..(n-part.loaded)
    icon(nil,w-382,45,37,n==0,self.browser.owner.path.."/picture.svg")
    text(label,"tfont",22,w-352,45,148,nil,n>0 and black or light)
    if self.pictures then rect(w-400,84,186,6,black) end
    rect(w-196,23,2,44,light)
    text(self.options and "Done" or "Aa","NotoSerif-Bold.ttf",31,w-101,45,164,"center")
    if self.options then rect(w-158,84,114,6,black) end
    rect(0,90,w,2,black)
    if self.options then self:drawOptions(text,rect) end
    box:paintTo(bb,self.margin,self.top)
    rect(0,h-74,w,2,light)
    rect(0,h-76,w*box.page_number/box.page_count,4,black)
    local s=self.browser.state
    local prev=self.index>1 and not self.busy
    local nextStory=(self.index<#s.stories or s.more) and not self.busy
    icon("chevron.left",39,h-36,38,not prev)
    text("Previous story","tfont",22,69,h-36,w*.29-78,nil,prev and black or light)
    icon("chevron.right",w-39,h-36,38,not nextStory)
    text("Next story","tfont",22,w-69,h-36,w*.29-78,"right",nextStory and black or light)
    if not self.busy then
        icon("chevron.left",w*.34,h-36,32,box.page_number<=1)
        icon("chevron.right",w*.66,h-36,32,box.page_number>=box.page_count)
    end
    local status=self.busy or ("Page "..box.page_number.." of "..box.page_count)
    text(status,"cfont",22,w/2,h-37,self.busy and w*.4 or w*.27,"center",gray)
end

function Reader:paintTo(bb)
    if not pcall(self.draw,self,bb) then
        UI:nextTick(function()
            self:close()
            notice("Couldn’t draw this page. Hold the headline for RSS Reader options.")
        end)
    end
end

function Reader.open(browser,story,publisher,painter,index,previous)
    local view=Reader:new{index=index,browser=browser,story=story,publisher=publisher,painter=painter}
    if not view:layout(story._roomMode or "feed",false,view.font) then return false end
    if previous then previous:close() end
    UI:show(view,"ui")
    UI:nextTick(function()
        if not view.closed then browser.owner:attempt(function() view:loadImages() end) end
    end)
    return true
end
return Reader
