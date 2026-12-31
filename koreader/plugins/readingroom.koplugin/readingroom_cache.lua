-- The cache is local to one account. URLs never appear in filenames.
local Assets=require("rssreader_html_resources")
local lfs=require("libs/libkoreader-lfs")
local Cache={}
local function directory(service,id)
    if not id then return end
    local sha=require("ffi/sha2").sha256
    local base=Assets.ensureBaseDirectory()
    if not sha or not base then return end
    local relative="rr-"..sha(service.."\0"..id)
    return {dir=base.."/"..relative,relative=relative,sha=sha}
end

function Cache.forService(owner,service)
    if G_reader_settings:readSetting("readingroom_auto_download")==false then return end
    local ok,value=pcall(function()
        local _,id=require("readingroom_offline").account(owner,service)
        return directory(service,id)
    end)
    if ok then return value end
end

function Cache.lookup(cache,part,files)
    if not cache then return end
    for _,group in ipairs(part.slots) do
        for _,src in ipairs(group) do
            if files[src] then break end
            local name=cache.sha(src)
            if lfs.attributes(cache.dir.."/"..name,"mode")=="file" then
                files[src]=cache.relative.."/"..name
                break
            end
        end
    end
end

function Cache.keep(cache,item)
    if not cache or not item.path then return end
    local name=cache.sha(item.url)
    local _,free=require("ffi/util").df(item.path)
    if not free or free<128*1024*1024 then return end
    if not lfs.attributes(cache.dir) then lfs.mkdir(cache.dir) end
    if os.rename(item.path,cache.dir.."/"..name) then return cache.relative.."/"..name end
end

function Cache.trim(cache,clear)
    if not cache or lfs.attributes(cache.dir,"mode")~="directory" then return end
    local limit=clear and 0 or (tonumber(G_reader_settings:readSetting("readingroom_image_mb")) or 128)*1024*1024
    local entries,total={},0
    for name in lfs.dir(cache.dir) do
        if name:match("^%x+$") or name:match("^%x+%.png$") then
            local path=cache.dir.."/"..name
            local stat=lfs.attributes(path)
            if stat then
                entries[#entries+1]={path=path,time=stat.modification,size=stat.size}
                total=total+stat.size
            end
        end
    end
    if total>limit then
        table.sort(entries,function(a,b)return a.time<b.time end)
        for _,entry in ipairs(entries) do
            if total<=limit then break end
            if os.remove(entry.path) then total=total-entry.size end
        end
    end
end

function Cache.clear(service,id)
    Cache.trim(directory(service,id),true)
end

-- Background downloads use their own staging area. Only validated image
-- files survive the job. Leave the live reader's temporary files alone.
function Cache.warm(cache,html,link,metadata)
    if not cache or not html then return end
    local images=require("readingroom_images")
    local part=images.prepare(html,link,metadata)
    if part.count==0 then return end
    local files={}
    Cache.lookup(cache,part,files)
    images.render(part,files)
    if part.loaded==part.count then return end
    local base=Assets.ensureBaseDirectory()
    local key="rrwarm_"..cache.sha(tostring({})..os.time()..(link or ""))
    local paths={}
    for i=1,2 do paths[i]=Assets.prepareAssetPaths(base,key..i) end
    pcall(images.download,part,files,paths,link,cache)
    for _,dir in ipairs(paths) do pcall(Assets.cleanupAssets,dir.assets_root) end
end
return Cache
