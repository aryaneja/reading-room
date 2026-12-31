-- Durable account-specific outbox. Credentials stay with the service plugins.
local store=require("readingroom_store")
local job=require("readingroom_job")
local net=require("ui/network/manager")
local Queue={}
local function context(owner,service)
    local client,id=require("readingroom_offline").account(owner,service)
    if not id or id=="" then return end
    local ok,path=pcall(store.location,service,id)
    if not ok then return end
    local file=path..".outbox"
    owner.outboxes=owner.outboxes or {}
    local q=owner.outboxes[file]
    if not q then
        q={file=file,items=(store.read(file) or {}).stories or {}}
        owner.outboxes[file]=q
    end
    return q,client
end
function Queue.offline()
    return net.isConnected and not net:isConnected()
end
function Queue.pending(owner,service)
    local q=context(owner,service)
    return q and q.items or {}
end
local function persist(q,items)
    if not store.write(q.file,{stories=items}) then return false end
    q.items=items
    return true
end
local function send(client,item)
    if item.kind=="read" then
        local method=item.unread and client.markStoryAsUnread or client.markStoryAsRead
        local ok,result=method(client,item.feed,{story_hash=item.id,story_feed_id=item.feed})
        return ok and not (type(result)=="table" and tonumber(result.code)==-1)
    end
    local api=setmetatable({settings={saveSetting=function()end,flush=function()end}},{__index=client})
    if item.kind=="save" then return api:apiAddBookmark({url=item.id}) end
    if item.kind=="star" or item.kind=="archive" then return api:apiBookmarkAction(item.kind,item.id) end
end
function Queue.drain(owner,service)
    if Queue.offline() then return end
    local q,client=context(owner,service)
    if not q or q.busy or not q.items[1] then return end
    local item=q.items[1]
    q.busy=item
    job(function()return send(client,item)end,function(ok)
        q.busy=nil
        if not ok or context(owner,service)~=q then return end
        local items={}
        for _,entry in ipairs(q.items) do if entry~=item then items[#items+1]=entry end end
        if not persist(q,items) then return end
        if item.kind=="archive" then require("readingroom_offline").remove(owner,item.id) end
        if client._readingRoom then
            for _,s in pairs(client._readingRoom.lists) do s.updated=0 end
        end
        if #items>0 then return Queue.drain(owner,service) end
        local browser=owner.active
        if browser and browser.section==service and browser.onNetworkConnected then browser:onNetworkConnected() end
        owner:scheduleDownloads(true)
    end)
end
function Queue.add(owner,service,item)
    local q=context(owner,service)
    if not q then return false end
    local items={}
    for _,entry in ipairs(q.items) do
        if entry.kind~=item.kind or entry.id~=item.id then
            items[#items+1]=entry
        elseif entry==q.busy and entry.unread==item.unread then return true end
    end
    items[#items+1]=item
    if not persist(q,items) then return false end
    Queue.drain(owner,service)
    return true
end
return Queue
