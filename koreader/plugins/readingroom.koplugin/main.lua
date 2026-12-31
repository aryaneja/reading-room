-- The two article services share one entry point and navigation menu.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UI = require("ui/uimanager")
local Info = require("ui/widget/infomessage")
local logger = require("logger")
local Room = WidgetContainer:extend{ name="readingroom" }
local launch=os.getenv("KOREADER_READING_ROOM")

-- Defer background work until the first screen has painted. The service
-- checks the last successful sync so tab changes don't re-download lists.
function Room:scheduleDownloads(force)
    if not UI.scheduleIn then return end
    if force then self.forceSync=true end
    if self.scheduledSync then return end
    self.scheduledSync=true
    UI:scheduleIn(2,function()
        self.scheduledSync=nil
        if not self.active or not UI:isWidgetShown(self.active) then return end
        local refresh=self.forceSync
        self.forceSync=nil
        self:attempt(function()
            local offline=require("readingroom_offline")
            local queue=require("readingroom_queue")
            for _,service in ipairs({"newsblur","instapaper"}) do queue.drain(self,service) end
            offline.auto(self,refresh)
            if not self.syncTimer then
                self.syncTimer=true
                UI:scheduleIn(offline.interval,function()
                    self.syncTimer=nil
                    if self.active and UI:isWidgetShown(self.active) then self:scheduleDownloads() end
                end)
            end
        end)
    end)
end

function Room:onNetworkConnected() self:scheduleDownloads() end
function Room:onResume() self:scheduleDownloads() end

local function notice(message)
    UI:show(Info:new{text=message,timeout=4})
end

function Room:attempt(action)
    local ok,err=pcall(action)
    if not ok then
        logger.warn("Reading Room action failed",err)
        notice("Couldn’t open this view.")
    end
end

-- Only close the old tab after the new one has opened. A cancelled login
-- or missing account must not leave the user in the file manager.
function Room:openSection(section,folder,previous)
    local rss,insta=self.ui.rssreader,self.ui.instapaper
    local browser
    if section=="instapaper" then
        if not insta then return notice("Enable the Instapaper plugin.") end
        browser=require("readingroom_instapaper").show(self,insta,folder)
    else
        if not rss then return notice("Enable the RSS Reader plugin.") end
        local news
        for _,account in ipairs(rss.accounts:getAccounts()) do
            if account.type=="newsblur" then news=account; break end
        end
        if not news then return rss:openAccountList({skip_restore=true}) end
        browser=require("readingroom_news").show(self,news)
    end
    if browser and previous then previous:close() end
    if browser then
        self.active=browser
        self:scheduleDownloads()
    end
    return browser
end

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

function Room:choices(title,items)
    local dialog
    local buttons={}
    for _,item in ipairs(items) do
        table.insert(buttons,{{text=item[1]:gsub("%s+"," "),font_face="NotoSans-Regular.ttf",font_bold=false,callback=function()
            UI:close(dialog)
            if item[2] then self:attempt(item[2]) end
        end}})
    end
    dialog=require("ui/widget/buttondialog"):new{title=title,buttons=buttons,width_factor=.78,
        title_face=require("ui/font"):getFace("NotoSans-Bold.ttf",20)}
    UI:show(dialog)
end

function Room:menu(browser)
    local rows={}
    for _,item in ipairs(self.recent or {}) do
        if self:available(item) then
            local name=item.section=="newsblur" and "NewsBlur" or "Instapaper"
            table.insert(rows,{name.." · "..(item.story.story_title or item.story.title or "Untitled"),function()
                if not self:available(item) then return end
                local target=browser
                if target.section~=item.section then
                    target=self:openSection(item.section,item.state.id,browser)
                elseif target.state~=item.state then
                    target:select(item.state.id)
                end
                if target and target.state==item.state then target:article(item.index) end
            end})
        end
    end
    local title=#rows>0 and "Continue reading" or nil
    table.insert(rows,{"Offline reading",function() require("readingroom_offline").menu(self) end})
    table.insert(rows,{"KOReader",function() browser:close() end})
    table.insert(rows,{"Back to Kindle",function() browser:close(); self.ui:onClose() end})
    self:choices(title,rows)
end

function Room:start(section)
    self:attempt(function()
        if section=="instapaper" or (not self.ui.rssreader and self.ui.instapaper) then
            self:openSection("instapaper")
        else
            self:openSection("newsblur")
        end
    end)
end

function Room:init()
    if self.ui.document or not self.ui.registerPostInitCallback then return end
    require("readingroom_device").configure()
    self.ui.menu:registerToMainMenu(self)
    self.ui:registerPostInitCallback(function()
        local bar=self.ui.title_bar
        if bar and bar.left_button then
            bar.left_button.callback=function() self:start() end
        end
        UI:nextTick(function()
            if not UI:isWidgetShown(self.ui) then return end
            local section=launch
            launch=nil
            if not section and UI:getTopmostVisibleWidget()~=self.ui then return end
            self:start(section)
        end)
    end)
end

function Room:addToMainMenu(items)
    items.readingroom={text="Reading Room",sorting_hint="tools",callback=function() self:start() end}
end

return Room
