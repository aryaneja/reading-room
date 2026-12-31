-- KOReader's own subprocess/pipe transport. Only results cross the pipe.
-- No credential, cookie, or article file is needed for background requests.
local UI = require("ui/uimanager")
local ffiutil = require("ffi/util")
local buffer = require("string.buffer")
local function execute(work)
    local ok, success, value = pcall(work)
    if ok and success then return {true,value} end
    return {false}
end

return function(work, finish)
    local pid, fd
    if ffiutil.runInSubProcess then
        pid, fd = ffiutil.runInSubProcess(function(_, out)
            local ok, data = pcall(buffer.encode,execute(work))
            ffiutil.writeToFD(out,ok and data or "",true)
        end,true)
    end
    if not pid then
        UI:nextTick(function() finish(unpack(execute(work))) end)
        return
    end
    local function collect()
        local done = ffiutil.isSubProcessDone(pid)
        -- Drain a large response as soon as the worker begins its single
        -- write, or it could be waiting on a full pipe at waitpid time.
        if not done and (ffiutil.getNonBlockingReadSize(fd) or 0)==0 then
            UI:scheduleIn(0.10,collect)
            return
        end
        local data = ffiutil.readAllFromFD(fd)
        if not done then ffiutil.isSubProcessDone(pid,true) end
        local ok,result = pcall(buffer.decode,data)
        if ok and type(result)=="table" then finish(result[1],result[2])
        else finish(false) end
    end
    UI:scheduleIn(0.08,collect)
end
