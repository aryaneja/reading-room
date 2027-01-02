-- NewsBlur reads run in forked workers. Reuse a worker's fresh login in
-- the parent and subsequent workers. No session data goes to disk or logs.
local job=require("readingroom_job")
local UI=require("ui/uimanager")
local logger=require("logger")
local Request={}
local messages={
    auth="Check your NewsBlur sign-in in RSS Reader.",
    premium="NewsBlur requires Premium for this feed.",
    timeout="NewsBlur timed out. Try refreshing again.",
    transport="Couldn’t reach NewsBlur. Try again shortly.",
    limited="NewsBlur is limiting requests. Try again later.",
    server="NewsBlur is temporarily unavailable.",
    response="NewsBlur returned an unexpected response.",
    failed="NewsBlur couldn’t refresh. Try again.",
}
local function classify(err)
    -- Errors from the RSS plugin may contain response bodies. Never print them.
    local s=tostring(err):lower()
    local code=tonumber(s:match("http (%d%d%d)"))
    if code==429 then return "limited" end
    if code==404 or code==410 then return "missing" end
    if code and code>=500 then return "server" end
    if code==401 or code==403 or s:find("credentials") or s:find("session cookie") or s:find("signed out") then return "auth" end
    if s:find("premium") then return "premium" end
    if s:find("timeout") or s:find("timed out") or s:find("wantread") then return "timeout" end
    if s:find("unreachable") or s:find("closed") or s:find("not found") or s:find("reset by peer") then return "transport" end
    if s:find("parse") then return "response" end
    return "failed"
end

function Request.message(reason)
    local net=require("ui/network/manager")
    if net.isConnected and not net:isConnected() then return "Offline. Reconnect to refresh NewsBlur." end
    return messages[reason] or messages.failed
end

-- Hold other reads behind the first one if a login is needed. Only retry
-- idempotent reads, once. Keep mutations on their existing ordered queue.
function Request.read(client,stage,work,done)
    if client._roomLogin then
        table.insert(client._roomLogin,function(ok,reason)
            if ok then Request.read(client,stage,work,done) else done(false,reason) end
        end)
        return
    end
    local waiting
    if not client.cookie or os.time()-(client.last_login or 0)>=1800 then
        waiting={}
        client._roomLogin=waiting
    end
    local function attempt(retrying)
        local cookie,login=client.cookie,client.last_login
        local started=os.time()
        job(function()
            local ran,ok,value,phase=pcall(work)
            local result={}
            if ran and ok then result.data=value
            else
                local err=ran and value or ok
                result.error=classify(err)
                result.status=tostring(err):match("HTTP (%d%d%d)")
                if phase=="publishers" or phase=="headlines" then result.phase=phase end
            end
            if client.cookie and (client.cookie~=cookie or client.last_login~=login) then
                result.cookie,result.csrf,result.time=client.cookie,client.csrf_token,client.last_login
            end
            return true,result
        end,function(received,result)
            if not received or not result then result={error="failed"} end
            if result.cookie and client.cookie==cookie and client.last_login==login then
                client.cookie,client.csrf_token,client.last_login=result.cookie,result.csrf,result.time
            end
            local reason=result.error
            if logger.info then
                logger.info("Reading Room NewsBlur",result.phase or stage,reason or "ok",result.status or "-",
                    os.time()-started,"s",retrying and "retry" or "first")
            end
            if not retrying then
                if cookie and (reason=="auth" or reason=="response") and os.time()-(login or 0)<1800 then
                    if client.cookie==cookie then client.cookie,client.csrf_token,client.last_login=nil,nil,nil end
                    return attempt(true)
                elseif reason=="transport" or reason=="timeout" or reason=="server" then
                    if UI.scheduleIn then return UI:scheduleIn(1,function()attempt(true)end) end
                    return attempt(true)
                end
            end
            if waiting then client._roomLogin=nil end
            done(not reason,reason or result.data)
            for _,resume in ipairs(waiting or {}) do resume(not reason,reason) end
        end)
    end
    attempt(false)
end
return Request
