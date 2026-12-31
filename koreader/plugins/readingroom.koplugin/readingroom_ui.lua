-- Shared layout and touch targets for all three Reading Room screens.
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
    self.body = self.h-220
    self.sourceSize = math.max(4,math.floor(self.body/64))
    self.pageSize = math.max(3,math.floor(self.body/122))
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
function View.painter(bb,scale,wraps)
    local function px(n) return round(n*scale) end
    local function rect(x,y,w,h,color)
        bb:paintRect(px(x),px(y),math.max(1,px(x+w)-px(x)),math.max(1,px(y+h)-px(y)),color)
    end
    local dpi = Screen:scaleBySize(100)/100
    local function text(value,font,size,x,y,width,align,color,wrap)
        value = clean(value)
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
        local widget=Icon:new{icon=name,file=file,width=px(size),height=px(size),dim=dim}
        widget:paintTo(bb,px(x-size/2),px(y-size/2))
        widget:free()
    end
    return text,rect,icon
end

local function age(timestamp)
    local time=tonumber(timestamp)
    if not time then return "" end
    if time>100000000000 then time=math.floor(time/1000) end
    local elapsed=os.time()-time
    if elapsed<60 then return "Now" end
    if elapsed<3600 then return math.floor(elapsed/60).."m" end
    if elapsed<86400 then return math.floor(elapsed/3600).."h" end
    return os.date("%d %b",time)
end


function View:header(bb)
    local text,rect,icon=View.painter(bb,self.scale,self.wraps)
    local w=self.w
    self.hits={}
    rect(0,0,w,self.h,white)
    rect(0,78,w,2,black)
    local function tab(id,title,x,span,name,size)
        local active=self.section==id
        local left=x+span/2-size/2
        icon(name,left+18,39,36,false,not name and self.owner.path.."/"..id..".png" or nil)
        text(title,active and "NotoSerif-Bold.ttf" or "NotoSerif-Regular.ttf",
            27,left+50,38,span-59,nil,active and black or gray)
        if active then rect(left-6,73,size+12,6,black) end
        self:hit(x,0,span,78,function()
            if active then return end
            if self.section~="home" then self:close() end
            if id~="home" then self.owner:openSection(id) end
        end)
    end
    tab("home","Home",0,w*.2,"home",133)
    tab("newsblur","NewsBlur",w*.2,w*.28,nil,186)
    tab("instapaper","Instapaper",w*.48,w*.3,nil,208)
    if self.refresh then
        icon(nil,w-44,39,36,false,self.owner.path.."/reload.svg")
        text("Refresh","tfont",22,w-73,39,130,"right")
        self:hit(w*.78,0,w*.22,78,function() self:refresh() end)
    else
        local power=require("device"):getPowerDevice()
        local charge=power and power:getCapacity()
        text(os.date("%H:%M")..(charge and "   ·   "..charge.."%" or ""),"cfont",21,w-28,39,w*.22-28,"right",gray)
    end
    return text,rect,icon
end

-- Both services use the same baseline grid and touch areas. A nil unread
-- flag denotes a saved article, where reading progress replaces read status.
function View:headline(text,rect,row,index,source,stamp,title,snippet,unread)
    local col=self.split
    local x,area=col+22,self.w-col-46
    local height=self.body/self.pageSize
    local top=148+(row-1)*height
    local stampWidth=unread==nil and 165 or 112
    if unread then rect(x,top+height*.15-5,10,10,black) end
    text(source,"tfont",18,x+(unread and 19 or 0),top+height*.15,area-stampWidth-23,nil,gray)
    text(stamp,"cfont",18,self.w-24,top+height*.15,stampWidth,"right",gray)
    local read=unread==false
    local summary=snippet and snippet~=""
    text(title,read and "NotoSerif-Regular.ttf" or "NotoSerif-Bold.ttf",
        24,x,top+height*(summary and .50 or .58),area,nil,read and gray or black,true)
    if summary then text(snippet,"cfont",19,x,top+height*.855,area,nil,gray) end
    if row<self.pageSize then rect(x,top+height-1,area,1,light) end
    self:hit(col,top,self.w-col,height,function(held) self:article(index,held) end,true)
end

function View:footer(text,rect,icon,leftPage,sourcePages,rightPage,more)
    local w,col,foot=self.w,self.split,self.h-72
    rect(0,foot,w,2,black)
    local function pager(left,origin,span,page,total,hasNext)
        local cy=foot+36
        local label=total and (page.." / "..total) or ("Page "..page)
        icon("chevron.left",origin+span*.16,cy,40,page<=1)
        text(label,"cfont",21,origin+span*.5,cy,span*.4,"center",gray)
        icon("chevron.right",origin+span*.84,cy,40,not hasNext)
        self:hit(origin,foot,span/2,100,function() self:page(left,-1) end)
        self:hit(origin+span/2,foot,span/2,100,function() self:page(left,1) end)
    end
    if sourcePages>1 then
        pager(true,0,col,leftPage,sourcePages,leftPage<sourcePages)
    else
        text("Hold a headline for options","cfont",19,col/2,foot+36,col-24,"center",gray)
    end
    pager(false,col,w-col,rightPage,nil,more)
end

View.age=age
return View
