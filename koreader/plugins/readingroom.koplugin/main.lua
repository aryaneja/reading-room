-- Reading Room: a small home screen on top of the stock file manager.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local View = require("readingroom_ui")
local UIManager = require("ui/uimanager")
local BB = require("ffi/blitbuffer")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local logger = require("logger")
local lfs = require("libs/libkoreader-lfs")
local BookList = require("ui/widget/booklist")

local Room = WidgetContainer:extend{ name = "readingroom" }
local Home = View:extend{section="home"}
local launch = os.getenv("KOREADER_READING_ROOM")
local serif, bold = "NotoSerif-Regular.ttf", "NotoSerif-Bold.ttf"
local function round(x) return math.floor(x + 0.5) end
local function notice(message)
    UIManager:show(InfoMessage:new{ text = message, timeout = 4 })
end

function Room:openSection(section,folder)
    local rss, insta = self.ui.rssreader, self.ui.instapaper
    if section == "instapaper" or section == "starred" then
        if not insta then return notice("Enable Instapaper in the plugin manager.") end
        return require("readingroom_instapaper").show(self,insta,section=="starred" and "starred" or folder)
    end
    if not rss then return notice("Enable RSS Reader in the plugin manager.") end
    if section == "offline" then return rss:onRSSReaderOffline() end
    for _, account in ipairs(rss.accounts:getAccounts()) do
        if account.type == "newsblur" then
            if section == "newsblur" then
                return require("readingroom_news").show(self,account)
            end
            return rss:openAccount(account)
        end
    end
    rss:openAccountList({ skip_restore = true })
end

-- Keep a single pointer to the last article in each open session. Changing
-- accounts or replacing a list invalidates the pointer.
function Room:remember(browser,story,index)
    self.recent=self.recent or {}
    for i=#self.recent,1,-1 do
        if self.recent[i].section==browser.section then table.remove(self.recent,i) end
    end
    table.insert(self.recent,1,{section=browser.section,state=browser.state,story=story,
        index=index,client=browser.client,cache=browser.cache})
end

function Room:available(item)
    if item.state.stories[item.index]~=item.story then return false end
    if item.section=="instapaper" then
        return require("readingroom_instapaper").available(self.ui.instapaper,item.cache,item.state)
    end
    local rss=self.ui.rssreader
    if not rss or item.client._roomState~=item.state or os.time()-item.state.updated>=600 then return false end
    for _,account in ipairs(rss.accounts:getAccounts()) do
        if account.type=="newsblur" then return rss.accounts:getNewsBlurClient(account)==item.client end
    end
    return false
end

function Home:onCloseWidget()
    if self.art then self.art:free() end
    self.owner.home=nil
end
function Home:onResume() self:invalidate() end
function Home:page(_,step) if step<0 then self:close() end end

-- Do no book or cover I/O when launching straight into either service.
function Home:history()
    if self.books then return self.books end
    local books={}
    local ui=self.owner.ui
    for i,entry in ipairs(require("readhistory").hist) do
        if i>24 or #books>=5 then break end
        local file=entry.file
        if file and not entry.dim and lfs.attributes(file,"mode")=="file" then
            local ok,props=pcall(ui.bookinfo.getDocProps,ui.bookinfo,file,nil,true)
            if not ok or not props then props={} end
            local info=BookList.getBookInfo(file) or {}
            local name=file:match("[^/]+$") or file
            table.insert(books,{title=props.title or props.display_title or entry.text or name:gsub("%.%w+$",""),
                source=props.authors or (file:match("/instapaper/") and "Instapaper")
                    or (file:match("/rssreader/") and "NewsBlur") or (file:match("%.([^./]+)$") or "Book"):upper(),
                progress=tonumber(info.percent_finished),open=function()
                    self:close()
                    require("apps/reader/readerui"):showReader(file)
                end})
        end
    end
    self.books=books
    return books
end

function Home:draw(bb)
    local text,rect,icon=self:header(bb)
    local w,h=self.w,self.h
    local dark,mid,line=BB.COLOR_BLACK,BB.COLOR_GRAY_4,BB.COLOR_GRAY_B
    local compact=h<1100
    local edge=40
    local mast=compact and 246 or 318
    local size=compact and 225 or 330
    local center=(mast+80)/2
    text("Reading Room",bold,compact and 52 or 66,edge,center-23,w-size-110)
    text(os.date("%A, %d %B"):gsub(" 0"," "),"cfont",25,edge,center+47,w-size-110,nil,mid)
    if not self.art then
        self.art=ImageWidget:new{file=self.owner.path.."/book.png",width=round(size*self.scale),
            height=round(size*.534*self.scale),scale_for_dpi=false}
    end
    self.art:paintTo(bb,round((w-edge-size)*self.scale),round((center-size*.267)*self.scale))
    rect(edge,mast,w-2*edge,3,dark)
    rect(edge,mast+7,w-2*edge,1,dark)
    local quickH=compact and 90 or 117
    local function shortcut(x,label,section)
        local cy=mast+quickH/2+4
        text(label,"tfont",25,x+16,cy,w/2-124)
        icon("chevron.right",x+w/2-edge-36,cy,35)
        self:hit(x,mast,w/2-edge,quickH,function() self.owner:openSection(section) end)
    end
    shortcut(edge,"Offline stories","offline")
    shortcut(w/2,"Starred articles","starred")
    rect(w/2,mast+26,1,quickH-45,line)
    local start=mast+quickH
    rect(edge,start,w-2*edge,2,dark)
    text("Continue reading",bold,32,edge,start+55,w-320)
    text("History","tfont",23,w-edge-35,start+55,160,"right")
    icon("chevron.right",w-edge-12,start+55,30)
    self:hit(w-240,start,240,99,function() self.owner.ui.history:onShowHist() end)
    start=start+106
    local items={}
    for _,item in ipairs(self.owner.recent or {}) do
        if self.owner:available(item) then
            local story=item.story
            table.insert(items,{title=story.story_title,source=item.section=="newsblur" and "NewsBlur" or "Instapaper",
                progress=story._roomPosition,open=function()
                    local browser=self.owner:openSection(item.section,item.state.id)
                    if browser and browser.state==item.state then browser:article(item.index) end
                end})
        end
    end
    for _,book in ipairs(self:history()) do table.insert(items,book) end
    local bottom=h-86
    local count=math.min(#items,math.floor((bottom-start)/108))
    if count==0 then
        text("Open a story or book to pick it up here.","cfont",26,w/2,(start+bottom)/2,w-100,"center",mid)
    else
        local row=math.min(172,(bottom-start)/count)
        for i=1,count do
            local item=items[i]
            local y=start+(i-1)*row
            if i>1 then rect(edge,y,w-2*edge,1,line) end
            text(item.source,"tfont",20,edge,y+row*.23,w-360,nil,mid)
            text(item.title,serif,29,edge,y+row*.63,w-125,nil,dark,true)
            if item.progress then
                local done=math.min(1,math.max(0,item.progress))
                rect(w-245,y+row*.23,104,4,line)
                if done>0 then rect(w-245,y+row*.23,104*done,4,dark) end
                text(round(done*100).."%","cfont",20,w-66,y+row*.23,72,"right",mid)
            end
            icon("chevron.right",w-edge-12,y+row*.6,32)
            self:hit(0,y,w,row,item.open)
        end
    end
    rect(0,bottom,w,2,dark)
    local function link(i,name,action)
        text(name,"tfont",24,w*(i+.5)/3,bottom+43,w/3-16,"center")
        if i>0 then rect(w*i/3,bottom+24,1,39,line) end
        self:hit(w*i/3,bottom,w/3,86,action)
    end
    link(0,"Files",function() self:close() end)
    link(1,"All feeds",function() self.owner:openSection("feeds") end)
    link(2,"Back to Kindle",function() self:close(); self.owner.ui:onClose() end)
end

function Home:paintTo(bb)
    local ok, err = pcall(self.draw,self,bb)
    if not ok then
        logger.warn("Reading Room layout failed",err)
        UIManager:nextTick(function() self:close() end)
    end
end

function Room:attempt(action)
    local ok, err = pcall(action)
    if not ok then
        logger.warn("Reading Room action failed",err)
        notice("Unable to open this view. The original plugin menus are available under Files.")
    end
end

function Room:showHome()
    if self.home or not UIManager:isWidgetShown(self.ui) then return end
    self.home = Home:new{owner=self}
    UIManager:show(self.home,"ui")
end

function Room:onReaderReady()
    local news = package.loaded.readingroom_news
    if news and self.ui.document then news.attachReader(self.ui) end
end

function Room:init()
    if self.ui.document or not self.ui.registerPostInitCallback then return end
    self.ui.menu:registerToMainMenu(self)
    self.ui:registerPostInitCallback(function()
        local bar = self.ui.title_bar
        if bar and bar.left_button then
            bar.left_button.callback = function() self:attempt(function() self:showHome() end) end
        end
        UIManager:nextTick(function()
            if not UIManager:isWidgetShown(self.ui) then return end
            local section = launch
            launch = nil
            -- Returning from a story can already have restored a service menu.
            if not section and UIManager:getTopmostVisibleWidget() ~= self.ui then return end
            self:attempt(function() self:showHome() end)
            if section == "newsblur" or section == "instapaper" then
                self:attempt(function() self:openSection(section) end)
            end
        end)
    end)
end

function Room:addToMainMenu(items)
    items.readingroom = {text="Reading Room", sorting_hint="tools",
        callback=function() self:attempt(function() self:showHome() end) end}
end

return Room
