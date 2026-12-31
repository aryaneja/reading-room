local limit=5*1024*1024
local function location(service,id)
    local storage=require("datastorage")
    local key=require("ffi/sha2").sha256(service.."\0"..id)
    return storage:getSettingsDir().."/readingroom-"..key..".json"
end

local function read(file)
    local f=io.open(file,"rb")
    if not f then return end
    local data=f:read(limit+1)
    f:close()
    if not data or #data>limit then return end
    local ok,value=pcall(require("dkjson").decode,data)
    if not ok then return end
    if type(value)=="table" and type(value.stories)=="table" then return value end
end

local function write(file,value)
    local data=require("dkjson").encode(value)
    if #data>limit then return false end
    local tmp=file..".part"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(data)
    if f:close() and ok and os.rename(tmp,file) then return true end
    os.remove(tmp)
    return false
end

return {location=location,read=read,write=write,remove=os.remove}
