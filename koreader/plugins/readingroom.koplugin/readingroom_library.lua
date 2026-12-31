-- Local Instapaper views. Searching a library never requests article parses.
local UI=require("ui/uimanager")
local store=require("readingroom_store")
local Offline=require("readingroom_offline")
local Queue=require("readingroom_queue")
local job=require("readingroom_job")
local Library={}
local names={resume="Continue",short="5 min or less",search="Search",shuffle="Shuffle",
    newest="Newest",oldest="Oldest",shortest="Shortest",longest="Longest",progress="Most read"}
local sorts={"newest","oldest","shortest","longest","progress"}
function Library.rows(rows,state)
    rows[#rows+1]={text="On this device",heading=true}
    for _,key in ipairs({"resume","short","search","sort","shuffle"}) do
        local active=key==state.view or (key=="sort" and state.sort)
        local title=key=="sort" and (state.sort and names[state.view] or "Sort unread") or names[key]
        rows[#rows+1]={text=title,localView=key,selected=active}
    end
end

local function contains(text,query)
    return type(text)=="string" and text:lower():find(query,1,true)
end
local function matches(item,file,query)
    if contains(item.story_title,query) or contains(item.author,query) or contains(item.story_permalink,query) then return true end
    local body=store.body(file,item)
    if not body then return false end
    body=require("util").htmlEntitiesToUtf8(body:gsub("<[^>]*>"," ")):gsub("%s+"," ")
    return contains(body,query)
end
local function choose(rows,view,query,file)
    local result={}
    for _,item in ipairs(rows) do
        local p=tonumber(item.progress) or 0
        local words=tonumber(item.word_count) or 0
        local include=true
        if view=="resume" then include=p>0 and p<1
        elseif view=="short" then include=words>0 and words<=1100
        elseif view=="search" then include=matches(item,file,query) end
        if include then result[#result+1]=item end
    end
    if view=="shuffle" then
        for i=#result,2,-1 do
            local j=math.random(i)
            result[i],result[j]=result[j],result[i]
        end
    else
        local function rank(item)
            local time=tonumber(item.timestamp) or 0
            local words=tonumber(item.word_count) or 0
            if view=="oldest" then return time end
            if view=="progress" then return -(tonumber(item.progress) or 0) end
            if view=="resume" then return -(tonumber(item.progress_timestamp) or time) end
            if view=="shortest" or view=="short" then return words>0 and words or math.huge end
            if view=="longest" then return -words end
            return -time
        end
        table.sort(result,function(a,b)
            local x,y=rank(a),rank(b)
            if x==y then return a.id<b.id end
            return x<y
        end)
    end
    return result
end

local function prompt(done)
    if UI.readingRoomSearch then return UI:readingRoomSearch(done) end
    local dialog
    local function close() UI:close(dialog) end
    dialog=require("ui/widget/inputdialog"):new{
        title="Search downloaded articles",input="",input_hint="Words, author or site",
        buttons={{{text="Cancel",callback=close},{text="Search",is_enter_default=true,callback=function()
            local text=dialog:getInputText()
            close()
            done(text)
        end}}},
    }
    UI:show(dialog)
    dialog:onShowKeyboard()
end

function Library.open(browser,key,query,done)
    if key=="sort" then
        local rows={}
        for _,id in ipairs(sorts) do
            rows[#rows+1]={names[id],function()Library.open(browser,id,nil,done)end}
        end
        return browser.owner:choices("Sort downloaded unread",rows)
    end
    if key=="search" and not query then
        return prompt(function(text)
            text=(text or ""):gsub("^%s+",""):gsub("%s+$","")
            if text~="" then Library.open(browser,key,text,done) end
        end)
    end
    local snapshot,file=Offline.snapshot(browser.owner,"instapaper")
    local state={id="library",view=key,query=query,stories={},seen={},rightPage=1,
        updated=os.time(),used=os.time(),total=0,downloaded=true,more=false}
    for _,id in ipairs(sorts) do if key==id then state.sort=true end end
    browser.loading,browser.status,browser.state=nil,nil,state
    browser:invalidate()
    local rows=snapshot and snapshot.stories or {}
    if #rows==0 then
        state.empty="Download unread articles first"
        return done(state,{})
    end
    local hidden,stars={},{}
    for _,action in ipairs(Queue.pending(browser.owner,"instapaper")) do
        if action.kind=="archive" then hidden[action.id]=true end
        if action.kind=="star" then stars[action.id]=true end
    end
    local pending=browser.plugin.getPendingProgress and browser.plugin:getPendingProgress() or {}
    local positions=browser.cache.positions or {}
    local items={}
    for _,original in ipairs(rows) do
        if not hidden[original.id] then
            local item={}
            for k,v in pairs(original) do if k~="story_content" then item[k]=v end end
            if stars[item.id] then item.starred="1" end
            local pos=pending[item.id] or positions[item.id]
            if pos and (tonumber(pos.progress_timestamp) or 0)>=(tonumber(item.progress_timestamp) or 0) then
                item.progress,item.progress_timestamp=pos.progress,pos.progress_timestamp
            end
            items[#items+1]=item
        end
    end
    local function finish(ok,result)
        if browser.state~=state or not UI:isWidgetShown(browser) then return end
        if not ok then state.empty="Couldn’t search downloads" end
        done(state,result or {})
    end
    if key=="search" then
        state.empty="Searching…"
        job(function()return true,choose(items,key,query:lower(),file)end,function(ok,result)
            state.empty=ok and "No matches" or nil
            finish(ok,result)
        end)
    else finish(true,choose(items,key)) end
end
return Library
