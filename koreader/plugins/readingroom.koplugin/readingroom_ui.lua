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
function View:onGesture(gesture)
    local pos = gesture.pos
    if not pos then return true end
    local x,y = pos.x/self.scale,pos.y/self.scale
    self.owner:attempt(function()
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

function View:hit(x,y,w,h,fn,holdable)
    table.insert(self.hits,{x=x,y=y,right=x+w,bottom=y+h,fn=fn,holdable=holdable})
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
    rect(0,0,w,self.h,white)
    rect(0,78,w,2,black)
    icon("appbar.menu",54,39,42)
    self:hit(0,0,112,78,function() self.owner:menu(self) end)
    local function tab(id,title,center,size)
        local active=self.section==id
        local left=center-size/2
        icon(nil,left+18,39,36,false,self.owner.path.."/"..id..".png")
        text(title,active and "NotoSans-Bold.ttf" or "NotoSans-Regular.ttf",
            27,left+50,38,size-28,nil,active and black or gray)
        if active then rect(left-6,73,size+12,6,black) end
        self:hit(center-150,0,300,78,function()
            if not active then self.owner:openSection(id,nil,self) end
        end)
    end
    tab("newsblur","NewsBlur",w/2-150,186)
    tab("instapaper","Instapaper",w/2+150,208)
    icon(nil,w-54,39,39,false,self.owner.path.."/reload.svg")
    self:hit(w-112,0,112,78,function()
        self:refresh()
        self.owner:scheduleDownloads(true)
    end)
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
    local meta=story.bookmark and 172 or 110
    local y=top+height*.20
    if story.download then
        rect(x,y+5,12,2,gray)
        rect(x+5,y-8,2,10,gray)
        rect(x+3,y-2,6,3,gray)
    elseif unread then rect(x,y-5,10,10,black) end
    text(source,"cfont",20,x+((unread or story.download) and 19 or 0),y,area-meta-21,nil,gray)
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
