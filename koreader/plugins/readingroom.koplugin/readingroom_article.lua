-- Reading Room's paginated NewsBlur article view.
local Input = require("ui/widget/container/inputcontainer")
local Html = require("ui/widget/htmlboxwidget")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local UI = require("ui/uimanager")
local Info = require("ui/widget/infomessage")
local BB = require("ffi/blitbuffer")
local Network = require("ui/network/manager")
local Assets = require("rssreader_html_resources")
local sanitize = require("rssreader_html_sanitizer").sanitize
local url = require("socket.url")
local util = require("util")
local job = require("readingroom_job")
local Reader = Input:extend{covers_fullscreen=true}
local black,white,gray,light=BB.COLOR_BLACK,BB.COLOR_WHITE,BB.COLOR_GRAY_4,BB.COLOR_GRAY_B
local setting="readingroom_news_text_size"
local imageTag="<%s*[Ii][Mm][Gg][^>]*>"
local sequence=0
local css=[[
@page { margin: 0; }
body { margin:0; padding:0; font-family:serif; line-height:1.38; text-align:left; color:#111; }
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
local function round(n) return math.floor(n+.5) end
local function escape(s)
    return (util.htmlEscape(util.htmlEntitiesToUtf8(tostring(s or ""))))
end
local allowed={}
for tag in ("article section main div span p br hr blockquote pre code em i b u strong small sub sup s del ins mark ol ul li dl dt dd h1 h2 h3 h4 h5 h6 figure figcaption table tr th td thead tbody tfoot"):gmatch("%w+") do
    allowed[tag]=true
end

-- Keep article structure but discard publisher styling and external
-- resources. Only the explicit image action can download anything.
local function prepare(raw,link)
    local count=0
    local html=(sanitize(raw) or ""):gsub("<!%-%-.-%-%->","")
    html=html:gsub("<[^>]+>",function(tag)
        local slash,name=tag:match("^<%s*(/?)%s*([%w]+)")
        if not name then return "" end
        name=name:lower()
        if allowed[name] then return "<"..slash..name..">" end
        if name~="img" or slash=="/" then return "" end
        if tag:match('%swidth%s*=%s*["\']?1[%s"\'>/]') or tag:match('%sheight%s*=%s*["\']?1[%s"\'>/]') then return "" end
        local src=tag:match([[%sdata%-src%s*=%s*["']([^"']+)]])
            or tag:match([[%sdata%-original%s*=%s*["']([^"']+)]])
            or tag:match([[%sdata%-lazy%-src%s*=%s*["']([^"']+)]])
            or tag:match([[%s[Ss][Rr][Cc]%s*=%s*["']([^"']+)]])
            or tag:match([[%s[Ss][Rr][Cc]%s*=%s*([^%s"'>]+)]])
        if not src then return "" end
        src=util.htmlEntitiesToUtf8(src)
        if src:match("^[%a][%w+%.%-]*:") and not src:match("^https?://") then return "" end
        if not src:match("^https?://") and link then src=url.absolute(link,src) end
        if not src or not src:match("^https?://") or src:find('[%c"<>]') then return "" end
        count=count+1
        return '<img src="'..src..'">'
    end)
    return {html=html,count=count}
end

function Reader:init()
    self.dimen=Screen:getSize()
    self.scale=math.min(self.dimen.w/1000,self.dimen.h/880)
    self.w,self.h=self.dimen.w/self.scale,self.dimen.h/self.scale
    self.margin=round(math.min(88,self.w*.047)*self.scale)
    self.top=round(114*self.scale)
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
        (byline~="" and byline or "NewsBlur")..'</div>'
end

function Reader:layout(mode,pictures,font)
    local story=self.story
    if not self.parts[mode] then
        local raw=mode=="full" and story._roomFull or story.story_content or story.content or ""
        self.parts[mode]=prepare(raw,self.link)
    end
    local part=self.parts[mode]
    local body=pictures and part.localHtml or part.html:gsub(imageTag,"")
    if not body:gsub("<[^>]*>",""):find("%S") and not pictures then
        body=part.count>0 and "<p>Tap Images to view this story.</p>" or "<p>No article text here. Try Full text.</p>"
    end
    local box=Html:new{dialog=self,dimen=Geom:new{x=0,y=0,w=self.dimen.w-2*self.margin,
        h=self.dimen.h-self.top-round(96*self.scale)}}
    local ok=pcall(function()
        local style=css
        if pictures then style=css.."img { max-height:"..math.floor(box.dimen.h*.83).."pt; }" end
        box:setContent(self.header..body,style,round(font*self.scale),false,false,pictures and part.base or nil)
        assert(box.page_count>0)
        local old=self.box
        if old and self.mode==mode then
            local page=1+math.floor((old.page_number-1)*box.page_count/old.page_count+.5)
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
    self.box,self.mode,self.pictures,self.font=box,mode,pictures,font
    story._roomMode=mode
    if UI:isWidgetShown(self) then UI:setDirty(self,"ui") end
    return true
end

function Reader:fullText()
    if self.mode=="full" then return end
    local story=self.story
    if story._roomFull then return self:layout("full",false,self.font) end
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
            return true,data.original_text
        end,function(ok,html)
            if ok then story._roomFull=html end
            if self.closed then return end
            self.busy=nil
            UI:setDirty(self,"ui")
            if not ok then return notice("NewsBlur couldn’t retrieve the full article. The feed version is still here.") end
            self.browser.owner:attempt(function() self:layout("full",false,self.font) end)
        end)
    end)
end

function Reader:images()
    local mode=self.mode
    local part=self.parts[mode]
    if self.pictures or part.localHtml then return self:layout(mode,not self.pictures,self.font) end
    if part.count==0 then return notice("No linked images in this version.") end
    Network:runWhenConnected(function()
        if self.closed or self.busy or mode~=self.mode then return end
        local base=Assets.ensureBaseDirectory()
        if not base then return notice("Can’t open the image cache.") end
        sequence=sequence+1
        local paths=Assets.prepareAssetPaths(base,"room_"..os.time().."_"..sequence)
        if not paths then return notice("Can’t open the image cache.") end
        self.busy="Getting images…"
        UI:setDirty(self,"ui")
        job(function()
            local html,assets=Assets.downloadAndRewrite(part.html,self.link,paths,{workers=2})
            if not assets or not assets.downloads or #assets.downloads==0 then return false end
            local files={}
            for _,item in ipairs(assets.downloads) do files[item.relative_src]=true end
            html=html:gsub(imageTag,function(tag)
                local src=tag:match('src="([^"]+)"')
                if src and files[src] then return '<img src="'..src..'">' end
                return ""
            end)
            return true,html
        end,function(ok,html)
            self.busy=nil
            if not ok or self.closed then
                Assets.cleanupAssets(paths.assets_root)
                if not self.closed then
                    UI:setDirty(self,"ui")
                    notice("No images downloaded. You can keep reading.")
                end
                return
            end
            part.root,part.base,part.localHtml=paths.assets_root,base,html
            self.browser.owner:attempt(function() self:layout(mode,true,self.font) end)
        end)
    end)
end

function Reader:turn(step)
    local box=self.box
    local page=box.page_number+step
    if page<1 or page>box.page_count then return end
    box:freeBb()
    box:setPageNumber(page)
    UI:setDirty(self,"partial")
end

function Reader:close()
    if UI:isWidgetShown(self) then UI:close(self,"ui") end
end
function Reader:onCloseWidget()
    self.closed=true
    if self.box then self.box:free(); self.box=nil end
    for _,part in pairs(self.parts) do if part.root then Assets.cleanupAssets(part.root) end end
end
function Reader:onSetDimensions() self:close() end
function Reader:onGesture(g)
    if not g.pos or self.closed then return true end
    self.browser.owner:attempt(function()
        local x,y=g.pos.x/self.scale,g.pos.y/self.scale
        if g.ges=="swipe" then
            if g.direction=="west" or g.direction=="north" then self:turn(1)
            elseif g.direction=="east" or g.direction=="south" then self:turn(-1) end
        elseif g.ges=="tap" then
            if y>92 then return self:turn(x<self.w*.36 and -1 or 1) end
            if x<205 then return self:close() end
            if self.busy then return end
            if x>=self.w-195 then
                local size=math.min(43,math.max(23,self.font+(x<self.w-97 and -2 or 2)))
                if size~=self.font and self:layout(self.mode,self.pictures,size) then
                    G_reader_settings:saveSetting(setting,size)
                end
            elseif x>=self.w-422 then self:images()
            elseif x>=self.w*.4-19 then self:fullText()
            elseif self.mode~="feed" then self:layout("feed",false,self.font) end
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
    tab("feed","Feed",w*.4-94,112)
    tab("full","Full text",w*.4+70,152)
    local n=self.parts[self.mode].count
    icon(nil,w-382,45,37,n==0,self.browser.owner.path.."/picture.svg")
    text("Images"..(n>0 and " "..n or ""),"tfont",22,w-352,45,148,nil,n>0 and black or light)
    if self.pictures then rect(w-400,84,186,6,black) end
    rect(w-196,23,2,44,light)
    text("A","tfont",25,w-156,45,44,"center",self.font<=23 and light or black)
    rect(w-144,44,15,3,self.font<=23 and light or black)
    text("A+","tfont",31,w-54,45,88,"center",self.font>=43 and light or black)
    rect(0,90,w,2,black)
    box:paintTo(bb,self.margin,self.top)
    rect(0,h-74,w,2,light)
    rect(0,h-76,w*box.page_number/box.page_count,4,black)
    icon("chevron.left",53,h-36,39,box.page_number<=1)
    icon("chevron.right",w-53,h-36,39,box.page_number>=box.page_count)
    local status=self.busy or ("Page "..box.page_number.." of "..box.page_count)
    text(status,"cfont",22,w/2,h-37,w-220,"center",gray)
end

function Reader:paintTo(bb)
    if not pcall(self.draw,self,bb) then
        UI:nextTick(function()
            self:close()
            notice("Couldn’t draw this page. Hold the headline for RSS Reader options.")
        end)
    end
end

function Reader.open(browser,story,publisher,painter)
    local view=Reader:new{browser=browser,story=story,publisher=publisher,painter=painter}
    if not view:layout(story._roomMode or "feed",false,view.font) then return false end
    UI:show(view,"ui")
    return true
end
return Reader
