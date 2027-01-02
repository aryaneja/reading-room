-- Minimal KOReader surface for the desktop preview. The real plugin owns
-- layout, hit targets, menus, list state, article formatting and navigation.
local _,host,width,height,start=...
local mod=package.loaded
local client=require("fixtures")
mod.fontlist={browserFont=function(name)return host.hasFont and host:hasFont(name)end}
local function noop() end
local function immediate(_,fn) fn() end
local function onlyKindle() host:notice("This action uses a Kindle plugin outside the preview.") end
local Widget={}
function Widget:extend(t)
    self.__index=self
    return setmetatable(t,self)
end
function Widget:new(t)
    local obj=self:extend(t)
    if obj.init then obj:init() end
    return obj
end
mod["ui/widget/container/widgetcontainer"]=Widget
mod["ui/widget/container/inputcontainer"]=Widget
mod["ui/geometry"]=Widget
mod["ffi/blitbuffer"]={COLOR_BLACK=0,COLOR_WHITE=255,COLOR_GRAY_4=68,COLOR_GRAY_E=238,COLOR_GRAY_B=187}
local screen={getSize=function()return {w=width,h=height}end,scaleBySize=function(_,n)return n*2 end}
-- Model Paperwhite levels without changing the computer's display settings.
local power={fl_min=0,fl_max=24,fl_warmth_min=0,fl_warmth_max=24,
    getCapacity=function()return 86 end,updateResumeFrontlightState=noop}
function power:frontlightIntensity()return G_reader_settings:readSetting("brightness") or 18 end
function power:setIntensity(n)G_reader_settings:saveSetting("brightness",n)end
function power:turnOffFrontlight()self:setIntensity(0)end
function power:toNativeWarmth(n)return math.floor(n*24/100+.5)end
function power:fromNativeWarmth(n)return math.floor(n*100/24+.5)end
function power:frontlightWarmth()return G_reader_settings:readSetting("warmth") or 0 end
function power:setWarmth(n)G_reader_settings:saveSetting("warmth",n)end
mod.device={screen=screen,getPowerDevice=function()return power end,
    hasFrontlight=function()return true end,hasNaturalLight=function()return true end}
function mod.device:canOpenLink()return host.openBrowser~=nil end
function mod.device:openLink(link)return host:openBrowser(link)end
mod["ui/font"]={getFace=function(_,name,size)return {name=name,size=size*2}end}
local Text=Widget:extend{free=noop}
function Text:getSize()
    return {w=host:measure(self.text,self.face.name,self.face.size,self.max_width),h=self.face.size}
end
function Text:paintTo(_,x,y)
    host:text(self.text,self.face.name,self.face.size,self.max_width,x,y,self.fgcolor)
end
mod["ui/widget/textwidget"]=Text
local Icon=Widget:extend{free=noop}
function Icon:paintTo(_,x,y)
    host:icon(self.file or self.icon,x,y,self.width,self.height,self.dim)
end
mod["ui/widget/imagewidget"]=Icon
mod["ui/widget/iconwidget"]=Icon
local Html=Widget:extend{free=noop,freeBb=noop,_render=noop,page_number=1}
function Html:setContent(body,css,font)
    self.page_count=math.floor(host:layout(body,css,font,self.dimen.w,self.dimen.h))
end
function Html:getLinkByPosition(pos)
    local href=host.linkAt and host:linkAt(pos.x,pos.y)
    if type(href)=="number" then return {page=href} end
    if href then return {uri=href} end
end
function Html:_findMatchesOnPage(n,title)
    return host.locate and host:locate(title)==n
end
function Html:zoom(path)if host.zoom then host:zoom(path) end end
function Html:setPageNumber(n) self.page_number=n end
function Html:setStrokeLevel(level) self.stroke=level end
function Html:paintTo(_,x,y) host:page(x,y,self.page_number,self.stroke) end
mod["ui/widget/htmlboxwidget"]=Html
local bb={}
function bb:paintRect(...) host:rect(...) end
function bb:paintRoundedRect(...) host:rect(...) end
function bb:paintBorder(...) host:border(...) end

local stack={}
local UI={setDirty=noop,forceRePaint=noop,nextTick=immediate}
function UI:readingRoomSearch(done)
    if host.search then done(host:search()) end
end
function UI:isWidgetShown(obj)
    for _,w in ipairs(stack) do if w==obj then return true end end
    return false
end
function UI:getTopmostVisibleWidget() return stack[#stack] end
function UI:show(w)
    if w.text then host:notice(w.text) else table.insert(stack,w) end
end
function UI:close(w)
    if #stack==2 then return onlyKindle() end
    for i=#stack,2,-1 do
        if stack[i]==w then table.remove(stack,i); break end
    end
    if w.onCloseWidget then w:onCloseWidget() end
    local parent=stack[#stack]
    if w.browser and w.browser.parent==parent and parent.box then
        parent:layout(parent.mode,parent.font)
    end
end
mod["ui/uimanager"]=UI
mod["ui/widget/infomessage"]=Widget
mod["ui/widget/buttondialog"]=Widget
mod.logger={warn=function(msg,err) error(msg.." "..tostring(err)) end}
mod["ui/network/manager"]={runWhenConnected=immediate}
mod["socketutil"]={set_timeout=noop,reset_timeout=noop}
mod["socket.http"]={request=function(opts)
    opts.sink("<title>Night trains</title><article><p>A sleeper train leaves the city every evening and reaches the coast by morning.</p></article>")
    return 1,200,{}
end}
mod["socket.url"]={escape=function(s)return s end}
mod.util={fixUtf8=function(s)return s end,
    htmlEntitiesToUtf8=function(s)
        return (s:gsub("&lt;","<"):gsub("&gt;",">"):gsub("&quot;",'"'):gsub("&amp;","&"))
    end,
    htmlEscape=function(s)return (s:gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")) end}
mod.rssreader_menu=Widget:extend{}
function mod.rssreader_menu:handleStoryAction(_,_,action,story,ctx)
    local read=action=="mark_read"
    story.read=read
    client.read[story.story_hash]=read
    self:_updateStoryEntry(ctx,{story},1)
end
mod.rssreader_menu_utils={
    isUnread=function(s)return not s.read end,
    setStoryReadState=function(s,v)s.read=v end,
    storyUniqueKey=function(s)return s.story_hash end,
    appendUniqueStory=function(list,seen,s)
        if seen[s.story_hash] then return false end
        seen[s.story_hash]=true
        table.insert(list,s)
        return true
    end,
    normalizeStoryLink=noop,
    storySnippet=function(s)return (s.story_content:gsub("<[^>]+>"," "):sub(1,160):gsub("[\194-\244][\128-\191]?$","")) end,
    replaceRightSingleQuoteEntities=function(s)return s end,
}
mod.rssreader_offline_sync={shouldSyncBeforeOpen=noop}
mod.readingroom_job=function(work,finish)finish(work())end
mod.rssreader_html_sanitizer={sanitize=function(s)return s end}
mod.rssreader_html_resources={
    ensureBaseDirectory=function()return "." end,
    prepareAssetPaths=function()return {assets_root="."} end,
    downloadAndRewrite=function(html)
        return html,{downloads={{url="https://example.invalid/rail.svg",relative_src="rail.svg"},
            {url="https://i.ytimg.com/vi/TrainDemo01/hqdefault.jpg",relative_src="rail.svg"}}}
    end,cleanupAssets=noop,
}
mod["ffi/sha2"]={} -- No filesystem cache or site requests in the preview.
mod["libs/libkoreader-lfs"]={attributes=function()return "file"end}
G_reader_settings={
    readSetting=function(t,k)
        if host.preference then return host:preference(k) end
        return t[k]
    end,
    saveSetting=function(t,k,v)
        if host.savePreference then host:savePreference(k,v) else t[k]=v end
    end,
}
os.getenv=noop
local downloads,bodies={},{}
mod.readingroom_store={
    location=function(service,id)return service..id end,
    read=function(key)return downloads[key] end,
    write=function(key,value)downloads[key]=value;return true end,
    remove=function(key)downloads[key]=nil;bodies[key]=nil end,
    body=function(key,item)return bodies[key] and bodies[key][item.id] end,
    exists=function(key,item)return bodies[key] and bodies[key][item.id]~=nil end,
    save=function(key,id,text)
        bodies[key]=bodies[key] or {}
        bodies[key][id]=text
        return true
    end,
    discard=function(key,id)if bodies[key] then bodies[key][id]=nil end end,
    prune=function(key,items)
        local keep={}
        for _,item in ipairs(items) do keep[item.id]=bodies[key] and bodies[key][item.id] end
        bodies[key]=keep
    end,
}
client.getCredentials=function()return "sample" end
client.instapaper.oauth_token="sample"
client.instapaper.adoptApiState=noop
client.instapaper.backgroundSync=noop
local ui={onClose=onlyKindle,
    devicelistener={onSetNightMode=function(_,enabled)G_reader_settings:saveSetting("night_mode",enabled)end},
    instapaper=client.instapaper,
    rssreader={onRSSReaderOffline=onlyKindle,openAccount=onlyKindle,accounts={
        getNewsBlurClient=function()return client end,
        getAccounts=function()return {{type="newsblur",name="Sample"}}end,
    }}}
UI:show(ui)
local room=require("main"):new{ui=ui,path="."}
room:start((start=="instapaper" or start=="saved") and "instapaper" or "newsblur")
if host.autoDownload then require("readingroom_offline").auto(room) end
if start=="saved" then stack[#stack]:article(1) end
return function(_,action,x,y,direction,endX)
    local w=stack[#stack]
    if w.buttons then
        if action=="choose" and w.buttons[x] then w.buttons[x][1].callback()
        elseif action=="back" or action=="tap" then UI:close(w) end
    elseif action=="article" or action=="full" then
        w:article(1)
        if action=="full" then stack[#stack]:fullText() end
    elseif action=="adjacent" and w.box and w.browser.adjacent and not w.options then
        w.browser:adjacent(w,x)
    elseif action=="back" and w.options then w:toggleOptions()
    elseif action=="back" and #stack>2 then UI:close(w)
    elseif action=="tap" or action=="swipe" or action=="hold" then
        w:onGesture{ges=action,pos={x=x,y=y},direction=direction,end_pos=endX and {x=endX}}
    end
    w=stack[#stack]
    if w.buttons then
        if host.dialog then
            local labels={}
            for _,row in ipairs(w.buttons) do table.insert(labels,row[1].text) end
            host:dialog(w.title or "",table.concat(labels,"\n"))
        end
        w=stack[#stack-1]
    end
    w:paintTo(bb)
    if w.box and not w.options and host.headline then
        host:headline(w.headline,w.publisher,w.titleHeight*w.scale)
    end
    if host.hit and not w.buttons then
        local items=w.options and w.controls or w.hits
        for _,hit in ipairs(items or {}) do
            local scale=w.scale
            host:hit(hit.x*scale,hit.y*scale,(hit.w or hit.right-hit.x)*scale,
                (hit.h or hit.bottom-hit.y)*scale,hit.holdable or false,hit.hint)
        end
    end
    if w.box and w.browser.section=="instapaper" then return "saved" end
    if w.section=="instapaper" then return "instapaper" end
    if w.box then return w.mode=="full" and "full" or "article" end
    return "news"
end
