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
local Tools=require("readingroom_reader_tools")
local Cache=require("readingroom_cache")
local Images = require("readingroom_images")
local Tables = require("readingroom_tables")
local Fonts = require("readingroom_fonts")
local Weight = require("readingroom_weight")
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
local typeHeight=346+extraRows
local barHeight=92
local sequence=0
local css=[[
@page { margin: 0; }
body { margin:0; padding:0; text-align:left; color:#111; }
h1 { font-family:sans-serif; font-size:1.46em; line-height:1.13; margin:.24em 0 .4em; }
h2,h3,h4,h5,h6 { font-size:1.12em; line-height:1.24; margin:.9em 0 .3em; }
.source { font:bold .77em sans-serif; color:#222; }
.byline { font: .72em sans-serif; color:#444; padding-bottom:.85em; margin-bottom:1.1em; border-bottom:1px solid #888; }
p { margin:0 0 .72em; }
a { color:#111; text-decoration:underline; }
h1 a { text-decoration:none; }
blockquote { margin:.8em 0 .9em .25em; padding-left:.85em; border-left:3px solid #777; font-style:italic; }
figure { margin:.65em 0; }
img { display:block; margin:.6em auto; max-width:100%; height:auto; }
figcaption,small { font:.8em sans-serif; color:#444; }
pre,code { font-family:monospace; white-space:pre-wrap; overflow-wrap:anywhere; font-size:.88em; }
pre { padding:.55em; background-color:#eee; margin:.65em 0; }
pre code { font-size:1em; }
dt { font-weight:bold; }
dd { margin:0 0 .6em 1em; }
.table-title { font:bold .88em sans-serif; margin:.8em 0 .4em; page-break-after:avoid; }
table { width:100%; border-collapse:collapse; border-spacing:0; margin:0 0 .8em; font-family:sans-serif; font-size:.88em; }
tr { page-break-inside:avoid; break-inside:avoid; }
th,td { padding:.34em .48em; text-align:left; vertical-align:top; border-bottom:1px solid #aaa; }
th { font-weight:bold; background-color:#eee; }
th p,td p { margin:0; }
.record { margin:.4em 0; padding:.3em 0; border-top:1px solid #999; font-size:.94em; }
.record b { font-family:sans-serif; }
ul,ol { margin:.5em 0 .8em 1.3em; padding:0; }
li { margin-bottom:.34em; }
ol.numbered { list-style-type:none; }
.destination { font:bold .85em sans-serif; border-top:1px solid #999; padding-top:.65em; }
.image-alt { font:italic .86em sans-serif; color:#444; }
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
    self.gutter=G_reader_settings:readSetting("readingroom_gutter") or 2
    self.align=G_reader_settings:readSetting("readingroom_align") or 1
    self.paragraph=G_reader_settings:readSetting("readingroom_paragraph") or 2
    self.progress=G_reader_settings:readSetting("readingroom_progress")~=false
    self.margin=round(math.min(88,self.w*.047)*self.scale)
    pcall(Tools.position,self,false)
    local selected=G_reader_settings:readSetting(familySetting)
    self.family=1
    for i,item in ipairs(families) do
        if item.name==selected then self.family=i end
    end
    self.depth=self.browser.depth
    self.files,self.roots={},{}
    self.base=Assets.ensureBaseDirectory()
    self.cache=Cache.forService(self.browser.owner,self.browser.service or self.browser.section)
    self.spacing=G_reader_settings:readSetting(spacingSetting)
    if not spacing[self.spacing] then self.spacing=2 end
    local bold=G_reader_settings:readSetting(boldSetting)
    -- Migrate the old on/off choice when the saved value is a boolean.
    self.bold=bold==true and 5 or math.min(5,math.max(0,math.floor(tonumber(bold) or 0)))
    self.font=math.min(43,math.max(23,tonumber(G_reader_settings:readSetting(setting)) or 30))
    self.parts={}
    -- In an aggregate list use the actual feed, never the aggregate ID.
    if self.browser.section=="newsblur" then
        local hash=tostring(self.story.story_hash or self.story.hash or "")
        local feed=self.story.story_feed_id or self.story.feed_id or hash:match("^(%d+):") or self.browser.state.id
        if feed and tostring(feed):match("^%d+$") then
            self.linkBlog=G_reader_settings:readSetting("readingroom_link_blog_"..feed)
            self.modeKey="readingroom_full_text_"..tostring(feed)
            self.preferFull=G_reader_settings:readSetting(self.modeKey)==true
        end
    end
    self.link=Images.remote(self.story.story_permalink) or Images.remote(self.story.permalink)
        or Images.remote(self.story.link) or Images.remote(self.story.url)
    local t=tonumber(self.story.timestamp)
    if t and t>100000000000 then t=math.floor(t/1000) end
    local author=type(self.story.author)=="string" and self.story.author or ""
    local byline=escape(author)
    if t then byline=byline..(byline~="" and " &nbsp;·&nbsp; " or "")..os.date("%d %B %Y",t) end
    local title=escape(self.story.story_title or self.story.title or "Untitled")
    if self.link then
        title='<a href="'..self.link:gsub("&","&amp;")..'">'..title..' ↗</a>'
    end
    self.header='<div class="source">'..escape(self.publisher)..'</div><h1>'..
        title..'</h1><div class="byline">'..
        (byline~="" and byline or (self.browser.section=="instapaper" and "Instapaper" or self.browser.section=="newsblur" and "NewsBlur" or ""))..'</div>'
end

function Reader:layout(mode,font)
    local story=self.story
    if not self.parts[mode] then
        local raw=mode=="full" and story._roomFull or story.story_content or story.content or ""
        local metadata=story._roomImages
        if mode=="full" and story._roomFullImages then metadata=story._roomFullImages end
        self.parts[mode]=Images.prepare(raw,self.link,metadata)
        Cache.lookup(self.cache,self.parts[mode],self.files)
    end
    local part=self.parts[mode]
    local margin=round(math.min(120,self.w*({.022,.047,.082})[self.gutter])*self.scale)
    local body=Tables.render(Images.render(part,self.files),(self.dimen.w-2*margin)/round(font*self.scale))
    body=Tools.decorate(part,body)
    require("readingroom_ui").minutes(story,mode=="full" and story._roomFull or story.story_content)
    if self.linkBlog and self.link then
        local domain=self.link:match("^https?://([^/]+)") or self.link
        body=body..'<p class="destination"><a href="'..self.link:gsub("&","&amp;")..'">Linked article · '..escape(domain)..' ↗</a></p>'
    end
    local pictures=part.loaded>0
    if not body:gsub("<[^>]*>",""):find("%S") and not pictures then
        if mode=="full" and part.count==0 then return false end
        body=part.count>0 and "<p>This story contains images only.</p>" or
            self.browser.section=="instapaper" and "<p>Instapaper returned no readable text.</p>" or "<p>No feed text. Tap the document icon for full text.</p>"
    end
    local top=round(34*self.scale)
    local bottom=barHeight+20
    local box=Html:new{dialog=self,dimen=Geom:new{x=0,y=0,w=self.dimen.w-2*margin,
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
        local style=declarations..css.."body {font-family:"..family..";line-height:"..spacing[self.spacing]..";}"
        style=style.."p {margin-bottom:"..({".35",".72","1.08"})[self.paragraph].."em;text-align:"
            ..(self.align==2 and "justify" or "left")..";}"
        if pictures then style=style.."img { max-height:"..math.floor(box.dimen.h*.83).."pt; }" end
        box:setContent(self.header..body,style,round(font*self.scale),false,false,self.base)
        assert(box.page_count>0)
        local old=self.box
        -- The text-only layout can be much shorter than the illustrated one.
        -- Keep Instapaper's exact fraction until the reader turns a page.
        if story._roomPosition and (not old or self.browser.section=="instapaper") then
            local fraction=math.max(0,math.min(1,story._roomPosition))
            box:setPageNumber(math.min(1+math.floor(fraction*box.page_count+.001),box.page_count))
        elseif old then
            local position=self.anchor or (old.page_number-1)/old.page_count
            local page=1+math.floor(position*box.page_count+.5)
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
    self.margin=margin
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
            story._roomFull=Images.withFeedVideos(result.text,story.story_content or story.content)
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
        require("readingroom_ui").connected(fetch)
    end
end

function Reader:showMode(mode)
    if not self:layout(mode,self.font) then return false end
    self:loadImages()
    return true
end

function Reader:loadImages()
    if self.closed or self.downloading or self.browser.section=="offline" then return end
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
        return Images.download(part,self.files,paths,self.link,self.cache)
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

-- Prefetch only the neighbour's existing text and images, never mark it read.
function Reader:preload()
    local browser=self.browser
    if not self.cache or not UI.scheduleIn or not browser.state then return end
    local nextStory=browser.state.stories[self.index+1]
    if not nextStory then return end
    UI:scheduleIn(1,function()
        if self.closed or self.downloading or (Network.isConnected and not Network:isConnected()) then return end
        job(function()
            local body=nextStory._roomFull or nextStory.story_content
            if nextStory.bookmark then
                body=require("readingroom_offline").instapaperBody(browser.owner,nextStory.bookmark.bookmark_id)
            end
            Cache.warm(self.cache,body,nextStory.story_permalink or nextStory.permalink,nextStory._roomImages)
            return true
        end,function()end)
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
    if self.moved then pcall(Tools.position,self,true) end
    if self.moved and self.browser.saveProgress then
        self.browser.owner:attempt(function() self.browser:saveProgress(self.story) end)
    end
    if self.box then self.box:free(); self.box=nil end
    for _,root in ipairs(self.roots) do cleanup(root) end
end
function Reader:onSetDimensions() self:close() end
-- Opening and dismissing the popup must leave the existing page intact.
function Reader:toggleOptions()
    self.options=not self.options
    self.layoutPanel=false
    self.anchor=self.options and (self.box.page_number-1)/self.box.page_count or nil
    self.controls,self.dragLight=nil,nil
    UI:setDirty(self,"ui")
end

function Reader:setBold(level)
    if self.bold==level then return end
    self.bold=level
    G_reader_settings:saveSetting(boldSetting,level)
    UI:setDirty(self,"ui")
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

function Reader:drawOptions(bb,text)
    local lights=require("readingroom_device").lights()
    local listener=self.browser.owner.ui.devicelistener
    local night=listener and listener.onSetNightMode
    local rows=#lights+(night and 1 or 0)
    local panelHeight=typeHeight+(rows>0 and rows*78+18 or 0)
    local width=900
    local left=math.max(44,self.w*self.bar.type-width/2)
    local top=self.h-barHeight-18-panelHeight
    local start,area=left+174,width-202
    local span=area/3
    self.popup={left=left,top=top,right=left+width,bottom=top+panelHeight}
    self.controls={}
    local function panel(x,y,w,h,r,color)
        bb:paintRoundedRect(round(x*self.scale),round(y*self.scale),round(w*self.scale),
            round(h*self.scale),color,round(r*self.scale))
    end
    panel(left+3,top+6,width,panelHeight,20,light)
    panel(left,top,width,panelHeight,20,black)
    panel(left+2,top+2,width-4,panelHeight-4,18,white)
    local function label(title,y)
        text(title,"tfont",23,left+26,y,138)
    end
    local function button(x,y,w,title,selected,fn,face,hint)
        panel(x+4,y-31,w-8,62,9,selected and black or BB.COLOR_GRAY_E)
        text(title,face or "tfont",23,x+w/2,y,w-18,"center",selected and white or black)
        table.insert(self.controls,{x=x,y=y-37,w=w,h=74,fn=fn,hint=hint})
    end
    local y=top+56
    for _,row in ipairs(lights) do
        local level,low,high=row.value,row.min,row.max
        local function set(n)
            n=math.max(low,math.min(high,n))
            if n==level then return end
            row.set(n)
            UI:setDirty(self,"ui")
        end
        label(row.title,y)
        button(start,y,92,"−",false,function()set(level-1)end,nil,"Decrease "..row.title)
        button(start+area-92,y,92,"+",false,function()set(level+1)end,nil,"Increase "..row.title)
        local track,length=start+118,area-288
        local fill=round(length*(level-low)/(high-low))
        panel(track,y-5,length,10,5,light)
        if fill>0 then panel(track,y-5,fill,10,5,black) end
        panel(track+fill-14,y-14,28,28,14,black)
        text(tostring(level),"tfont",25,start+area-130,y,64,"center")
        table.insert(self.controls,{x=track-20,y=y-37,w=length+40,h=74,slider=true,
            hint=row.title.." "..level.." of "..high,fn=function(x)
                set(low+round((x-track)*(high-low)/length))
            end})
        y=y+78
    end
    if night then
        local dark=G_reader_settings:readSetting("night_mode")==true
        label("Dark mode",y)
        for i,title in ipairs({"Off","On"}) do
            local enabled=i==2
            button(start+(i-1)*area/2,y,area/2,title,dark==enabled,function()
                listener:onSetNightMode(enabled)
            end,nil,"Dark mode "..title)
        end
        y=y+78
    end
    if rows>0 then
        panel(left+30,y-31,width-60,2,0,light)
        y=y+18
    end
    if self.layoutPanel then
        local function options(title,field,labels)
            label(title,y)
            for i,name in ipairs(labels) do
                local cell=area/#labels
                button(start+(i-1)*cell,y,cell,name,self[field]==i,function()
                    self:change(field,"readingroom_"..field,i)
                end)
            end
            y=y+78
        end
        options("Margins","gutter",{"Narrow","Normal","Wide"})
        options("Paragraphs","paragraph",{"Close","Normal","Open"})
        options("Alignment","align",{"Left","Justified"})
        label("Progress",y)
        button(start,y,area/2,self.progress and "On" or "Off",self.progress,function()
            self.progress=not self.progress
            G_reader_settings:saveSetting("readingroom_progress",self.progress)
            UI:setDirty(self,"ui")
        end)
        button(start+area/2,y,area/2,"Back to fonts",false,function()
            self.layoutPanel=false
            UI:setDirty(self,"ui")
        end)
        return
    end
    label("Typeface",y)
    for i,item in ipairs(families) do
        button(start+((i-1)%3)*span,y+math.floor((i-1)/3)*78,span,item.name,self.family==i,function()
            self:change("family",familySetting,i)
        end,item.face)
    end
    y=y+78+extraRows
    label("Size",y)
    button(start,y,span,"A−",false,function()
        self:change("font",setting,math.max(23,self.font-2))
    end)
    button(start+span,y,span,self.font.." · Layout",false,function()
        self.layoutPanel=true
        UI:setDirty(self,"ui")
    end,nil,"Page layout")
    button(start+span*2,y,span,"A+",false,function()
        self:change("font",setting,math.min(43,self.font+2))
    end)
    y=y+78
    label("Bold",y)
    for level=0,5 do
        button(start+level*area/6,y,area/6,tostring(level),self.bold==level,function()
            self:setBold(level)
        end)
    end
    y=y+78
    label("Spacing",y)
    for i,name in ipairs({"Compact","Normal","Wide"}) do
        button(start+(i-1)*span,y,span,name,self.spacing==i,function()
            self:change("spacing",spacingSetting,i)
        end)
    end
end

-- The footer is the only chrome. Positions also define the touch targets.
local newsBar={back=.065,mode=.19,type=.315,page=.45,unread=.58,save=.695,prev=.81,next=.935}
local linkBar={back=.07,type=.35,page=.50,save=.925}
local savedBar={back=.07,star=.21,type=.35,page=.50,delete=.74,archive=.925}

function Reader:barTap(action)
    if action=="back" then
        self:close()
        if self.browser.back then self.browser.back() end
        return
    end
    if self.busy then return end
    if action=="type" then self:toggleOptions()
    elseif action=="mode" then self:toggleMode()
    elseif action=="star" then self.browser:star(self.story,self)
    elseif action=="delete" or action=="archive" then
        self.browser:manage(self.story,action,self)
    elseif action=="save" then
        if self.saved then return notice("Already saved to Instapaper.") end
        require("readingroom_links").menu(self,self.link,"save")
    elseif action=="unread" then
        self.browser:setUnread(self.story,not self.story._roomUnread)
        UI:setDirty(self,"ui")
    elseif action=="prev" then self.browser:adjacent(self,-1)
    elseif action=="next" then self.browser:adjacent(self,1) end
end

function Reader:onGesture(g)
    if not g.pos or self.closed then return true end
    self.browser.owner:attempt(function()
        local x,y=g.pos.x/self.scale,g.pos.y/self.scale
        local footer=y>=self.h-barHeight
        if self.options then
            -- Commit a drag on release to avoid a full e-ink repaint per step.
            local dragging=self.dragLight
            self.dragLight=nil
            if g.ges=="pan_release" and dragging then return dragging(x) end
            if g.ges=="pan" and g.start_pos then
                x,y=g.start_pos.x/self.scale,g.start_pos.y/self.scale
            elseif g.ges~="tap" and g.ges~="swipe" then return end
            for _,button in ipairs(self.controls or {}) do
                if x>=button.x and x<button.x+button.w and y>=button.y and y<button.y+button.h then
                    if g.ges=="tap" then return button.fn(x) end
                    if button.slider then
                        if g.end_pos then return button.fn(g.end_pos.x/self.scale) end
                        self.dragLight=button.fn
                    end
                    return
                end
            end
            if g.ges~="tap" then return end
            local popup=self.popup
            if not popup or x<popup.left or x>=popup.right or y<popup.top or y>=popup.bottom then
                self:toggleOptions()
            end
        elseif footer and not self.immersive then
            if g.ges~="tap" then return end
            -- Pick the closest control. The page counter is a dead zone.
            local nearest,distance=nil,.069
            for action,position in pairs(self.bar) do
                local delta=math.abs(x/self.w-position)
                if delta<distance then nearest,distance=action,delta end
            end
            if nearest=="page" and distance<.043 then return Tools.contents(self,1) end
            if nearest and nearest~="page" then return self:barTap(nearest) end
        elseif g.ges=="swipe" then
            if g.direction=="west" or g.direction=="north" then self:turn(1)
            elseif g.direction=="east" or g.direction=="south" then self:turn(-1) end
        elseif g.ges=="hold" and self.browser.section=="newsblur" and self.link then
            require("readingroom_links").menu(self,self.link,true)
        elseif g.ges=="tap" then
            local part=self.parts[self.mode]
            if (part.links or self.link or part.loaded>0) and self.box.getLinkByPosition then
                local ok,hit=pcall(self.box.getLinkByPosition,self.box,{x=g.pos.x-self.margin,y=g.pos.y-self.top})
                if ok and hit then
                    -- MuPDF resolves local references to zero-based pages.
                    if hit.page and hit.page>=0 then
                        if hit.page+1==self.box.page_number then return end
                        return self:turn(hit.page+1-self.box.page_number)
                    end
                    if hit.uri and Tools.handle(self,hit.uri) then return end
                    if hit.uri then return require("readingroom_links").menu(self,hit.uri) end
                end
            end
            if math.abs(x/self.w-.5)<.075 or (footer and self.immersive) then
                self.immersive=not self.immersive
                return UI:setDirty(self,"ui")
            end
            self:turn(x<self.w*.425 and -1 or 1)
        end
    end)
    return true
end

function Reader:draw(bb)
    local text,rect,icon=self.painter(bb,self.scale,nil,self.browser.owner.path)
    local w,h,box=self.w,self.h,self.box
    rect(0,0,w,h,white)
    Weight.apply(box,self.bold)
    box:paintTo(bb,self.margin,self.top)
    if self.immersive then return end
    if self.options then self:drawOptions(bb,text) end
    local bar,cy=self.bar,h-barHeight/2
    rect(0,h-barHeight,w,2,light)
    icon("chevron.left",w*bar.back,cy,43)
    if bar.save then
        if self.saved then
            icon("check",w*bar.save,cy,40)
        else
            icon(nil,w*bar.save,cy,38,not self.link or self.busy~=nil,self.browser.owner.path.."/instapaper.png")
        end
    end
    if bar.mode then
        local s=self.browser.state
        icon(self.story._roomUnread and "mail.fill" or "mail",w*bar.unread,cy,40)
        icon("chevron.first",w*bar.prev,cy,41,self.index<=1 or self.busy~=nil)
        icon("chevron.last",w*bar.next,cy,41,(self.index>=#s.stories and not s.more) or self.busy~=nil)
        icon(self.mode=="full" and "article.fill" or "article",w*bar.mode,cy,42)
        if self.request then icon("more",w*bar.mode,cy+31,23) end
    elseif bar.star then
        icon(tonumber(self.story.bookmark.starred)==1 and "star.full" or "star.empty",w*bar.star,cy,41)
        icon("delete",w*bar.delete,cy,41,self.busy~=nil)
        icon("archive",w*bar.archive,cy,41,self.busy~=nil or self.browser.state.id=="archive")
    end
    icon("text",w*bar.type,cy,45)
    if self.options then rect(w*bar.type-30,h-barHeight,60,5,black) end
    local count=tonumber(self.story.word_count or (self.story.bookmark and self.story.bookmark.word_count)) or self.story._words
    local minutes=self.progress and not self.busy and count and count>0 and box.page_count>1
        and math.ceil(count*(box.page_count-box.page_number+1)/box.page_count/220)
    if self.progress then rect(0,h-barHeight,round(w*box.page_number/box.page_count),3,black) end
    text(box.page_number.." / "..box.page_count,"cfont",24,w*bar.page,cy-(minutes and 12 or 0),w*.152,"center",gray)
    if minutes then text(minutes.." min left","cfont",17,w*bar.page,cy+17,w*.13,"center",gray) end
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
    view.bar=browser.section=="instapaper" and savedBar or browser.section=="newsblur" and newsBar or linkBar
    local cached=view.preferFull and story._roomFull and view:layout("full",view.font)
    if not cached and not view:layout("feed",view.font) then return false end
    if previous then previous:close() end
    UI:show(view,"ui")
    view:preload()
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
