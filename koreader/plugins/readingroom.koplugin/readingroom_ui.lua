-- Shared layout and touch targets for both article lists.
local Icon = require("ui/widget/iconwidget")
local UI = require("ui/uimanager")
local Input = require("ui/widget/container/inputcontainer")
local Text = require("ui/widget/textwidget")
local Font = require("ui/font")
local Screen = require("device").screen
local BB = require("ffi/blitbuffer")

local View=Input:extend{covers_fullscreen=true}
local black, white, gray, light = BB.COLOR_BLACK, BB.COLOR_WHITE, BB.COLOR_GRAY_4, BB.COLOR_GRAY_B
local function round(n) return math.floor(n + 0.5) end
local function clean(s)
    return (tostring(s or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

function View:init()
    self.dimen = Screen:getSize()
    self.scale = math.min(self.dimen.w/1000, self.dimen.h/880)
    self.w, self.h = self.dimen.w/self.scale, self.dimen.h/self.scale
    self.split = math.min(425,round(self.w*0.34))
    self.start = self.section=="instapaper" and 80 or 148
    self.body = self.h-self.start-72
    self.sourceSize = math.max(4,math.floor(self.body/64))
    self.pageSize = math.max(3,math.floor(self.body/108))
    self.hits,self.wraps={},{}
end

function View:invalidate()
    if UI:isWidgetShown(self) then UI:setDirty(self, "ui") end
end

function View:close()
    if UI:isWidgetShown(self) then UI:close(self,"ui") end
end

function View:onShowingReader() self:close() end
function View:onSetDimensions() self:close() end
function View:toggleOptions()
    self.options=not self.options
    self.controls,self.dragLight=nil,nil
    self:invalidate()
end

function View:paint(bb)
    self:draw(bb)
    if self.options then
        local text=View.painter(bb,self.scale,self.wraps,self.owner.path)
        require("readingroom_display").panel(self,bb,text,self.owner)
    end
end

function View:onGesture(gesture)
    local pos = gesture.pos
    if not pos then return true end
    local x,y = pos.x/self.scale,pos.y/self.scale
    self.owner:attempt(function()
        if self.options then return require("readingroom_display").gesture(self,gesture,x,y) end
        if gesture.ges=="swipe" then
            if not self.page then return end
            local dir = gesture.direction
            if dir=="west" or dir=="north" then self:page(x<self.split,1)
            elseif dir=="east" or dir=="south" then self:page(x<self.split,-1) end
        elseif gesture.ges=="tap" or gesture.ges=="hold" then
            for _,hit in ipairs(self.hits) do
                if x>=hit.x and x<hit.right and y>=hit.y and y<hit.bottom then
                    if gesture.ges=="tap" or hit.holdable then hit.fn(gesture.ges=="hold") end
                    break
                end
            end
        end
    end)
    return true
end

function View:hit(x,y,w,h,fn,holdable,hint)
    table.insert(self.hits,{x=x,y=y,right=x+w,bottom=y+h,fn=fn,holdable=holdable,hint=hint})
end

-- Use actual device font metrics and wrap at word boundaries. TextWidget
-- truncates only the final line, including titles without spaces.
function View.painter(bb,scale,wraps,path)
    local function px(n) return round(n*scale) end
    local function rect(x,y,w,h,color)
        bb:paintRect(px(x),px(y),math.max(1,px(x+w)-px(x)),math.max(1,px(y+h)-px(y)),color)
    end
    local dpi = Screen:scaleBySize(100)/100
    local function text(value,font,size,x,y,width,align,color,wrap)
        value = clean(value)
        if font=="tfont" then font="NotoSans-Bold.ttf"
        elseif font=="cfont" then font="NotoSans-Regular.ttf" end
        local face = Font:getFace(font,math.max(1,round(size*scale/dpi)))
        local function measure(str)
            local label=Text:new{text=str,face=face,padding=0}
            local w=label:getSize().w
            label:free()
            return w<=px(width)
        end
        local function line(str,cy)
            local label=Text:new{text=str,face=face,padding=0,max_width=px(width),fgcolor=color or black}
            local dims=label:getSize()
            local offset=align=="right" and dims.w or align=="center" and round(dims.w/2) or 0
            label:paintTo(bb,px(x)-offset,px(cy)-round(dims.h/2))
            label:free()
        end
        local key=wrap and (font..":"..size..":"..width..":"..value)
        local cut=key and wraps[key]
        if cut then
            if cut==0 then return line(value,y) end
            line(value:sub(1,cut-1),y-size*.62)
            return line(value:sub(cut+1),y+size*.62)
        end
        if key then wraps[key]=0 end
        if wrap and not measure(value) then
            local ends={}
            for j in value:gmatch("() ") do table.insert(ends,j) end
            local low,high=0,#ends
            while low<high do
                local middle=math.ceil((low+high)/2)
                if measure(value:sub(1,ends[middle]-1)) then low=middle else high=middle-1 end
            end
            if low>0 then
                wraps[key]=ends[low]
                line(value:sub(1,ends[low]-1),y-size*0.62)
                line(value:sub(ends[low]+1),y+size*0.62)
                return
            end
        end
        line(value,y)
    end
    local function icon(name,x,y,size,dim,file)
        local widget=Icon:new{file=file or path.."/icons/"..name..".svg",width=px(size),height=px(size),dim=dim}
        widget:paintTo(bb,px(x-size/2),px(y-size/2))
        widget:free()
    end
    return text,rect,icon
end

function View:header(bb)
    local text,rect,icon=View.painter(bb,self.scale,self.wraps,self.owner.path)
    local w=self.w
    self.hits={}
    self.siteIcon=icon
    self.siteQueue={}
    rect(0,0,w,self.h,white)
    rect(0,78,w,2,black)
    icon("appbar.menu",54,39,42)
    self:hit(0,0,100,78,function() self.owner:menu(self) end,false,"Menu")
    local offline=require("readingroom_offline")
    icon("download",135,39,34)
    text(offline.status(self.owner),"cfont",20,164,39,w*.32-173,nil,gray)
    self:hit(100,0,w*.32-100,78,function() offline.menu(self.owner) end,false,"Offline reading")
    local function tab(id,title,center)
        local active=self.section==id
        icon(nil,center,38,42,false,self.owner.path.."/"..id..".png")
        if active then rect(center-44,73,88,6,black) end
        self:hit(center-w*.08,0,w*.16,78,function()
            if not active then self.owner:openSection(id,nil,self) end
        end,false,title)
    end
    tab("newsblur","NewsBlur",w*.40)
    tab("instapaper","Instapaper",w*.58)
    local listener=self.owner.ui.devicelistener
    if require("device").hasFrontlight and require("device"):hasFrontlight() then
        icon("sun",w-242,39,39)
        self:hit(w-290,0,96,78,function() self:toggleOptions() end,false,"Display settings")
    end
    if listener and listener.onSetNightMode then
        icon("moon",w-146,39,38)
        self:hit(w-194,0,96,78,function()
            listener:onSetNightMode(not G_reader_settings:readSetting("night_mode"))
            self:invalidate()
        end,false,"Toggle dark mode")
    end
    icon(nil,w-54,39,39,false,self.owner.path.."/reload.svg")
    self:hit(w-98,0,98,78,function()
        self:refresh()
        self.owner:scheduleDownloads(true)
    end,false,"Refresh")
    return text,rect,icon
end

-- Compute once per text version. Never estimate from the list description.
function View.minutes(story,body)
    local count=tonumber(story.word_count or (story.bookmark and story.bookmark.word_count))
    local raw=body or story._roomFull or story.story_content or story.content
    if count and count<=0 then count=nil end
    if not count and type(raw)=="string" and story._countBytes~=#raw then
        local plain=raw:gsub("<[^>]*>"," "):gsub("&%w+;"," ")
        local _,words=plain:gsub("%S+","")
        story._countBytes,story._words=#raw,words
    end
    count=count or story._words
    return count and count>0 and (math.ceil(count/220).." min") or ""
end

function View.connected(callback)
    local net=require("ui/network/manager")
    if net.turnOnWifiAndWaitForConnection and not net:isConnected() then
        return net:turnOnWifiAndWaitForConnection(callback)
    end
    return net:runWhenConnected(callback)
end

function View.age(timestamp,now)
    local time=tonumber(timestamp)
    if not time or time<=0 then return "" end
    if time>100000000000 then time=time/1000 end
    now=now or os.time()
    if time>now+86400 then return "" end
    local age=now-time
    if age<60 then return "Now" end
    if age<3600 then return math.floor(age/60).."m ago" end
    if age<86400 then return math.floor(age/3600).."h ago" end
    if age<604800 then return math.floor(age/86400).."d ago" end
    return os.date(os.date("%Y",time)==os.date("%Y",now) and "%d %b" or "%d %b %y",math.floor(time))
end

function View:headline(text,rect,row,index,source,title,story,unread)
    local col=self.split
    local x,area=col+22,self.w-col-46
    local height=self.body/self.pageSize
    local top=self.start+(row-1)*height
    local stamp=View.minutes(story)
    if story.bookmark and (story._roomPosition or 0)>0 then
        local percent=math.min(100,math.floor(100*story._roomPosition+.5)).."%"
        stamp=stamp~="" and (percent.." · "..stamp) or percent
    end
    local age=View.age(story.timestamp)
    local meta=stamp~="" and math.max(70,#stamp*10) or 0
    local ageWidth=age~="" and 103 or 0
    local y=top+height*.20
    if story.download then
        rect(x,y+5,12,2,gray)
        rect(x+5,y-8,2,10,gray)
        rect(x+3,y-2,6,3,gray)
    elseif unread then rect(x,y-5,10,10,black) end
    local offset=(unread or story.download) and 19 or 0
    require("readingroom_sites").paint(self,text,rect,x+offset,y,story,source)
    offset=offset+33
    text(source,"cfont",20,x+offset,y,area-meta-ageWidth-offset-10,nil,gray)
    if age~="" then text(age,"cfont",19,self.w-24-meta-(meta>0 and 16 or 0),y,94,"right",gray) end
    if stamp~="" then text(stamp,"cfont",19,self.w-24,y,meta,"right",gray) end
    local read=unread==false
    text(title,read and "NotoSans-Regular.ttf" or "NotoSans-Bold.ttf",
        24,x,top+height*.62,area,nil,read and gray or black,true)
    if row<self.pageSize then rect(x,top+height-1,area,1,light) end
    self:hit(col,top,self.w-col,height,function(held) self:article(index,held) end,true)
end

function View:footer(text,rect,icon,leftPage,sourcePages,rightPage,more)
    local w,col,foot=self.w,self.split,self.h-72
    rect(0,foot,w,2,black)
    local function pager(left,origin,span,page,total,hasNext)
        local cy=foot+36
        local label=total and (page.." / "..total) or tostring(page)
        icon("chevron.left",origin+span*.16,cy,40,page<=1)
        text(label,"cfont",21,origin+span*.5,cy,span*.4,"center",gray)
        icon("chevron.right",origin+span*.84,cy,40,not hasNext)
        self:hit(origin,foot,span/2,100,function() self:page(left,-1) end)
        self:hit(origin+span/2,foot,span/2,100,function() self:page(left,1) end)
    end
    if self.status and #self.state.stories>0 then
        text(self.status,"cfont",21,col/2,foot+36,col-20,"center",gray)
    elseif sourcePages>1 then
        pager(true,0,col,leftPage,sourcePages,leftPage<sourcePages)
    end
    local s=self.state
    local total=s.total or (not s.more and #s.stories or nil)
    local pages=total and math.ceil(total/self.pageSize)
    if more or rightPage>1 then
        pager(false,col,w-col,rightPage,pages,more)
    end
end

return View
