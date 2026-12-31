-- Reading Room: a small home screen on top of the stock file manager.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen
local Geom = require("ui/geometry")
local BB = require("ffi/blitbuffer")
local TextWidget = require("ui/widget/textwidget")
local ImageWidget = require("ui/widget/imagewidget")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local logger = require("logger")
local lfs = require("libs/libkoreader-lfs")
local BookList = require("ui/widget/booklist")

local Room = WidgetContainer:extend{ name = "readingroom" }
local Home = InputContainer:extend{ covers_fullscreen = true }
local launch = os.getenv("KOREADER_READING_ROOM")
local serif, bold = "NotoSerif-Regular.ttf", "NotoSerif-Bold.ttf"
local function round(x) return math.floor(x + 0.5) end
local function notice(message)
    UIManager:show(InfoMessage:new{ text = message, timeout = 4 })
end

function Room:openSection(section)
    local rss, insta = self.ui.rssreader, self.ui.instapaper
    if section == "instapaper" or section == "starred" then
        if not insta then return notice("Enable Instapaper in the plugin manager.") end
        if section == "instapaper" then return insta:onInstapaperUnread() end
        return insta:ensureOnlineAndLoggedIn(function() insta:fetchAndShowArticles("starred") end)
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

function Home:releaseArt()
    for _, widget in ipairs(self.art or {}) do widget:free() end
    self.art = {}
end

function Home:close()
    if UIManager:isWidgetShown(self) then UIManager:close(self, "ui") end
end

function Home:onCloseWidget()
    self:releaseArt()
    self.owner.home = nil
end

function Home:onShowingReader()
    self:close()
end

function Home:onSetDimensions()
    self:close()
end

function Home:onResume()
    UIManager:setDirty(self, "ui")
end

function Home:onGesture(gesture)
    if gesture.ges == "tap" then
        local pos = gesture.pos
        for _, hit in ipairs(self.hits) do
            if pos.x >= hit.x and pos.x < hit.right and pos.y >= hit.y and pos.y < hit.bottom then
                self.owner:attempt(hit.action)
                break
            end
        end
    elseif gesture.ges == "swipe" and gesture.direction == "east" then
        self:close()
    end
    return true
end

function Home:init()
    self.dimen = Screen:getSize()
    self.hits, self.art, self.books = {}, {}, {}
    local max_items = self.dimen.h >= 1.15 * self.dimen.w and 3 or 1
    local ui = self.owner.ui
    for _, entry in ipairs(require("readhistory").hist) do
        local file = entry.file
        if file and not entry.dim and lfs.attributes(file, "mode") == "file" then
            local ok, props = pcall(ui.bookinfo.getDocProps, ui.bookinfo, file, nil, true)
            if not ok or not props then props = {} end
            local info = BookList.getBookInfo(file) or {}
            local title = props.title or props.display_title or entry.text or file:match("[^/]+$")
            local source = props.authors or (file:match("/instapaper/") and "Instapaper")
                or (file:match("/rssreader/") and "NewsBlur") or (file:match("%.([^./]+)$") or "Book"):upper()
            table.insert(self.books, { title = title:gsub("%s+", " "), source = source:gsub("%s+", " "),
                file = file, progress = tonumber(info.percent_finished) })
            if #self.books >= max_items then break end
        end
    end
end

-- Allocate images only when the home screen is actually visible. Keep them
-- through partial e-ink repaints and release them when entering a document.
function Home:artwork(name, w, h)
    local key = name .. w
    if not self.art[key] then
        self.art[key] = ImageWidget:new{ file = self.owner.path .. "/" .. name .. ".png",
            width = w, height = h, scale_for_dpi = false }
    end
    return self.art[key]
end

function Home:cover(book, w, h)
    if not book.checked_cover then
        book.checked_cover = true
        local ext = (book.file:match("%.([^./]+)$") or ""):lower()
        if ext == "epub" or ext == "pdf" or ext == "mobi" or ext == "azw3" then
            local bookinfo = self.owner.ui.bookinfo
            local ok, bitmap = pcall(bookinfo.getCoverImage, bookinfo, nil, book.file)
            if ok and bitmap then
                local image = ImageWidget:new{ image = bitmap, width = w, height = h, scale_factor = 0 }
                self.art[book.file] = image
                image:getSize()
            end
        end
    end
    return self.art[book.file]
end

function Home:draw(bb)
    local width, height = self.dimen.w, self.dimen.h
    local ui = self.owner.ui
    local compact = height < 1.15 * width
    local unit = math.min(width / 1000, height / (compact and 1080 or 1220))
    local function px(n) return round(n * unit) end
    local left = round((width - px(900)) / 2)
    local function X(v) return left + px(v) end
    local dpi = Screen:scaleBySize(100) / 100
    local dark, mid, line = BB.COLOR_BLACK, BB.COLOR_GRAY_4, BB.COLOR_GRAY_B
    local function text(str, font, size, x, y, limit, align, color)
        local face = Font:getFace(font, math.max(1, round(size * unit / dpi)))
        local label = TextWidget:new{ text = str, face = face, max_width = px(limit),
            fgcolor = color or dark, padding = 0 }
        local box = label:getSize()
        local shift = align == "right" and box.w or align == "center" and round(box.w/2) or 0
        label:paintTo(bb, X(x) - shift, px(y) - round(box.h/2))
        label:free()
    end
    local function rule(y, c, weight)
        bb:paintRect(left, px(y), px(900), math.max(1,px(weight or 1)), c or line)
    end
    local function hit(x,y,w,h,action)
        table.insert(self.hits,{ x=X(x), y=px(y), right=X(x+w), bottom=px(y+h), action=action })
    end
    local function section(name) return function() self.owner:openSection(name) end end
    self.hits = {}
    bb:paintRect(0,0,width,height,BB.COLOR_WHITE)
    text(os.date("%A, %d %B"):gsub(" 0"," "), "cfont", 26, 0, 52, 580)
    local power = Device:getPowerDevice()
    local charge = power and power:getCapacity()
    local status = os.date("%H:%M") .. (charge and ("     " .. charge .. "%") or "")
    text(status, "cfont", 26, 900, 52, 300, "right")
    rule(92, dark, 3)
    text("Reading Room", bold, 70, 0, 193, 608)
    self:artwork("book",px(264),px(141)):paintTo(bb,X(633),px(115))
    rule(284, dark, 3)
    rule(291, dark)
    local function arrow(x,y,size)
        local a = px(size)
        self:artwork("arrow",a,a):paintTo(bb,X(x),px(y)-round(a/2))
    end
    local function card(x, name, label, subtitle, extra, extra_action)
        bb:paintBorder(X(x),px(334),px(435),px(244),math.max(2,px(3)),dark,px(18))
        self:artwork(name,px(78),px(78)):paintTo(bb,X(x+30),px(361))
        arrow(x+352,392,50)
        text(label, bold, 48, x+30, 481, 377)
        text(subtitle, "cfont", 28, x+31, 536, 375, nil, mid)
        hit(x,334,435,244,section(name))
        text(extra, "tfont", 27, x+217, 633, 425, "center")
        hit(x,585,435,99,section(extra_action))
    end
    card(0,"newsblur","NewsBlur","Browse publishers","Offline stories","offline")
    card(465,"instapaper","Instapaper","Unread articles","Starred articles","starred")
    bb:paintRect(X(449),px(610),px(2),px(46),line)
    rule(687, dark, 2)
    local bottom = height / unit - 126
    local row = math.min(179,(bottom-787)/math.max(1,#self.books))
    local function history() ui.history:onShowHist() end
    text("Continue reading", serif, 41, 0, 740, 590)
    text("History", "tfont", 28, 854, 740, 220, "right")
    arrow(866,740,33)
    hit(600,690,300,94,history)
    if #self.books == 0 then
        text("Your recent books and articles will appear here.", "cfont", 28,
            0, 783+(bottom-783)/2, 896, nil, mid)
    end
    for index,book in ipairs(self.books) do
        local y = 786+(index-1)*row
        if index > 1 then rule(y) end
        local h = math.min(130, row-20)
        local w = round(h*0.71)
        local top = y+(row-h)/2
        local cover = self:cover(book,px(w),px(h))
        if cover then
            cover:paintTo(bb,X(0),px(top))
        else
            bb:paintRect(X(0),px(top),px(w),px(h),BB.COLOR_GRAY_E)
            bb:paintRect(X(0),px(top),px(5),px(h),dark)
            bb:paintRect(X(10),px(top),px(1),px(h),mid)
            text(book.title:match("^[A-Za-z0-9]") or "¶", serif, 0.36*h, w*0.55, y+row/2, w*0.74, "center")
        end
        local x = w+30
        text(book.title, "tfont", 31, x, y+row*0.34, 898-x)
        text(book.source, "cfont", 25, x, y+row*0.64, 665-x, nil, mid)
        if book.progress then
            local done = math.max(0, math.min(1,book.progress))
            bb:paintRect(X(686),px(y+row*0.64),px(112),px(5),line)
            if done > 0 then bb:paintRect(X(686),px(y+row*0.64),math.max(1,px(112*done)),px(5),dark) end
            text(round(done*100).."%", "cfont", 24, 900, y+row*0.64, 96, "right")
        end
        hit(0,y,900,row,function()
            self:close()
            require("apps/reader/readerui"):showReader(book.file)
        end)
    end
    rule(bottom, dark, 3)
    local function nav(x,w,title,callback)
        text(title,"tfont",30,x+w/2,bottom+60,w-12,"center")
        hit(x,bottom,w,126,callback)
    end
    nav(0,252,"Files",function() self:close() end)
    nav(252,292,"All feeds",section("feeds"))
    nav(544,356,"Back to Kindle",function() self:close(); ui:onClose() end)
    for _,x in ipairs({252,544}) do bb:paintRect(X(x),px(bottom+34),px(2),px(52),line) end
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
