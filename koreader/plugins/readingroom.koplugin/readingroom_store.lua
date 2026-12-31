-- Keep just titles and IDs in the index, including during pagination.
-- Older snapshots contain inline text and are still readable.
local limit=16*1024*1024
local function location(service,id)
    local storage=require("datastorage")
    local key=require("ffi/sha2").sha256(service.."\0"..id)
    return storage:getSettingsDir().."/readingroom-"..key..".json"
end

local function read(file)
    local f=io.open(file,"rb")
    if not f then return end
    -- Avoid allocating the maximum index size for a small library.
    local size=f:seek("end")
    if not size or size>limit or not f:seek("set") then f:close();return end
    local data=f:read("*a")
    f:close()
    if not data or #data>limit then return end
    local ok,value=pcall(require("dkjson").decode,data)
    if not ok then return end
    if type(value)=="table" and type(value.stories)=="table" then return value end
end

local function atomic(file,data)
    local tmp=file..".part"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(data)
    if f:close() and ok and os.rename(tmp,file) then return true end
    os.remove(tmp)
    return false
end

local function write(file,value)
    local data=require("dkjson").encode(value)
    return #data<=limit and atomic(file,data)
end

local function bodyPath(file,id)
    return file..".articles/"..require("ffi/sha2").sha256(tostring(id))
end

local function save(file,id,text)
    local dir=file..".articles"
    local lfs=require("libs/libkoreader-lfs")
    if lfs.attributes(dir,"mode")~="directory" and not lfs.mkdir(dir) then return false end
    local _,free=require("ffi/util").df(dir)
    if free<#text+128*1024*1024 then return false end
    return atomic(bodyPath(file,id),text)
end

local function body(file,item)
    if item.story_content then return item.story_content end
    local f=io.open(bodyPath(file,item.id),"rb")
    if not f then return end
    local data=f:read("*a")
    f:close()
    return data
end

local function prune(file,stories)
    local dir=file..".articles"
    local lfs=require("libs/libkoreader-lfs")
    if lfs.attributes(dir,"mode")~="directory" then return end
    local keep={}
    for _,story in ipairs(stories) do keep[bodyPath(file,story.id)]=true end
    for name in lfs.dir(dir) do
        local path=dir.."/"..name
        if (name:match("^%x+$") or name:match("^%x+%.part$")) and not keep[path] then os.remove(path) end
    end
end

local function remove(file)
    os.remove(file)
    os.remove(file..".part")
    prune(file,{})
    os.remove(file..".articles")
    return not require("libs/libkoreader-lfs").attributes(file)
end

return {location=location,read=read,write=write,remove=remove,save=save,body=body,prune=prune,
    exists=function(file,item)
        return item.story_content~=nil or require("libs/libkoreader-lfs").attributes(bodyPath(file,item.id),"mode")=="file"
    end,
    discard=function(file,id) os.remove(bodyPath(file,id)) end}
