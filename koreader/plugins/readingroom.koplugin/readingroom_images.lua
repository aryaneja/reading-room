local Assets=require("rssreader_html_resources")
local url=require("socket.url")
local util=require("util")
local sanitize=require("rssreader_html_sanitizer").sanitize
local Images={}

-- RSS Reader normalizes stories without retaining NewsBlur's image lists.
-- Observe just this request so metadata-only illustrations can be recovered.
function Images.fetchStories(client,id,options)
    local proxy=setmetatable({},{__index=client})
    local metadata={}
    function proxy:authorizedRequest(request)
        local ok,data=client:authorizedRequest(request)
        if ok and type(data)=="table" and type(data.stories)=="table" then
            for _,entry in ipairs(data.stories) do
                if entry.story_hash then
                    metadata[entry.story_hash]={secure=entry.secure_image_urls,original=entry.image_urls,
                        words=tonumber(entry.word_count or entry.story_word_count)}
                end
            end
        end
        return ok,data
    end
    local ok,result=proxy:fetchStories(id,options)
    if ok then
        for _,story in ipairs(result.stories or {}) do
            story._roomImages=metadata[story.story_hash]
            if story._roomImages then story.word_count=story._roomImages.words end
        end
    end
    return ok,result
end

local function remote(src,link)
    if type(src)~="string" or src=="" then return end
    src=util.htmlEntitiesToUtf8(src):match("^%s*(.-)%s*$")
    if src:match("^//") then src="https:"..src end
    if not src:match("^https?://") then
        if not link or src:sub(1,1)=="#" or not url.absolute or src:find("^[%a][%w%.+%-]*:") or src:match("^#") then return end
        src=url.absolute(link,src)
    end
    if not src or src:find('[%c"<>\\]') then return end
    local authority=src:match("^https?://([^/%?#]+)")
    if not authority or authority:find("@",1,true) then return end
    local host=authority:lower():gsub(":%d+$",""):gsub("%.$","")
    -- Ignore local resources, IP literals and single-label hostnames.
    if not host:match("^[%w%.%-]+%.[a-z][a-z]+$") or host:match("%.local$") or host:match("%.localhost$") then return end
    return (src:gsub(" ","%%20"))
end

Images.remote=remote

local function attributes(tag)
    local attrs={}
    for name,_,value in tag:gmatch([[%s([%w%-]+)%s*=%s*(["'])(.-)%2]]) do
        attrs[name:lower()]=value
    end
    for name,value in tag:gmatch([[%s([%w%-]+)%s*=%s*([^%s"'>]+)]]) do
        attrs[name:lower()]=attrs[name:lower()] or value
    end
    return attrs
end

local function candidates(a,link)
    local result,seen={},{}
    local function add(value)
        local src=remote(value,link)
        if src and not seen[src] then
            result[#result+1]=src
            seen[src]=true
        end
    end
    add(a["data-src"])
    add(a["data-original"])
    add(a["data-lazy-src"])
    local set=a["data-srcset"] or a.srcset
    if set and not set:match("^data:") then
        local best,score
        for item in set:gmatch("[^,]+") do
            local src,n,unit=item:match("^%s*(%S+)%s*([%d%.]*)([wx]?)")
            local width=(tonumber(n) or 1)*(unit=="w" and 1 or 800)
            local diff=math.abs(width-1264)
            if not score or diff<score then best,score=src,diff end
        end
        add(best)
    end
    add(a.src)
    return result
end

local allowed={}
for tag in ("article section main div span p br hr blockquote pre code em i b u strong small sub sup s del ins mark ol ul li dl dt dd h1 h2 h3 h4 h5 h6 figure figcaption table tr th td thead tbody tfoot"):gmatch("%w+") do
    allowed[tag]=true
end

function Images.prepare(raw,link,metadata)
    local slots={}
    local function insert(sources)
        if #sources==0 then return "" end
        slots[#slots+1]=sources
        return '<img data-slot="'..#slots..'">'
    end
    local html=(sanitize(raw) or ""):gsub("<!%-%-.-%-%->","")
    html=html:gsub("<[^>]+>",function(tag)
        local slash,name=tag:match("^<%s*(/?)%s*([%w]+)")
        if not name then return "" end
        name=name:lower()
        if name=="a" then
            if slash=="/" then return "</a>" end
            local href=remote(attributes(tag).href,link)
            if href then return '<a href="'..href:gsub("&","&amp;")..'">' end
            return "<a>"
        end
        if allowed[name] then return "<"..slash..name..">" end
        if name~="img" or slash=="/" then return "" end
        local a=attributes(tag)
        if a.style and a.style:lower():match("display%s*:%s*none") then return "" end
        for _,dim in ipairs({"width","height"}) do
            local value=(a[dim] or ""):lower():gsub("px%s*$","")
            if value:match("^%s*[01]%s*$") then return "" end
        end
        return insert(candidates(a,link))
    end)
    if metadata and #slots==0 then
        local secure=type(metadata.secure)=="table" and metadata.secure or {}
        local original=type(metadata.original)=="table" and metadata.original or {}
        local lead={}
        for i=1,math.max(#secure,#original) do
            lead[#lead+1]=insert(candidates({["data-src"]=secure[i],src=original[i]},link))
        end
        html=table.concat(lead)..html
    end
    return {html=html,slots=slots,count=#slots,loaded=0,links=html:find('<a href=',1,true)~=nil}
end

local function stored(sources,files)
    for _,src in ipairs(sources) do
        if files[src] then return files[src] end
    end
end

function Images.render(part,files)
    part.loaded=0
    return (part.html:gsub('<img data%-slot="(%d+)">',function(i)
        local relative=stored(part.slots[tonumber(i)],files)
        if not relative then return "" end
        part.loaded=part.loaded+1
        return '<img src="'..relative..'">'
    end))
end

-- Reject successful HTTP responses that are actually challenge/error pages.
local function valid(item)
    if not item.path then return true end -- simulated asset
    local file=io.open(item.path,"rb")
    if not file then return false end
    local head=file:read(512)
    file:close()
    if not head then return false end
    return head:sub(1,3)=="\255\216\255" or head:sub(1,4)=="\137PNG"
        or head:match("^GIF8") or head:match("^BM") or head:find("<svg[%s>]")
        or head:sub(9,12)=="WEBP" or head:match("^....ftypavif")
        or head:sub(1,4)=="II*\0" or head:sub(1,4)=="MM\0*"
end

-- Separate staging directories keep a retry from removing successful files.
function Images.download(part,files,paths,link)
    local fetched={}
    for attempt,dir in ipairs(paths) do
        local tags,seen={},{}
        for _,sources in ipairs(part.slots) do
            if not stored(sources,files) and not stored(sources,fetched) then
                local src=sources[attempt] or sources[1]
                if not seen[src] then
                    tags[#tags+1]='<img src="'..src..'">'
                    seen[src]=true
                end
            end
        end
        if #tags==0 then break end
        local ok,_,assets=pcall(Assets.downloadAndRewrite,table.concat(tags),link,dir,{workers=2})
        if ok and assets then
            for _,item in ipairs(assets.downloads or {}) do
                if seen[item.url] and valid(item) then fetched[item.url]=item.relative_src end
            end
        end
    end
    return true,fetched
end
return Images
