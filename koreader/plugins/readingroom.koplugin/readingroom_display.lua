-- Shared lighting controls for the library and reader.
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local black,white,light=BB.COLOR_BLACK,BB.COLOR_WHITE,BB.COLOR_GRAY_B
local function round(n) return math.floor(n+.5) end
local Display={}
function Display.panel(self,bb,text,owner,height,anchor)
    local lights=require("readingroom_device").lights()
    local listener=owner.ui.devicelistener
    local night=listener and listener.onSetNightMode
    local rows=#lights+(night and 1 or 0)
    local panelHeight=(height or 34)+rows*78+(height and rows>0 and 18 or 0)
    local width=900
    local left=height and math.max(44,self.w*self.bar.type-width/2) or self.w-width-32
    local top=height and anchor-panelHeight or 96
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
                UI:setDirty(self,"ui")
            end,nil,"Dark mode "..title)
        end
        y=y+78
    end
    if height and rows>0 then
        panel(left+30,y-31,width-60,2,0,light)
        y=y+18
    end
    return label,button,start,area,span,y
end

function Display.gesture(self,g,x,y)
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
end
return Display
