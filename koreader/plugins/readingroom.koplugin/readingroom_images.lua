local Assets=require("rssreader_html_resources")
local url=require("socket.url")
local util=require("util")
local sanitize=require("rssreader_html_sanitizer").sanitize
local Html=require("readingroom_html")
local Images={}

-- RSS Reader normalizes stories without retaining NewsBlur's image lists.
-- Observe just this request so metadata-only illustrations can be recovered.
function Images.fetchStories(client,id,options)
    local proxy=setmetatable({},{__index=client})
    local metadata={}
    local limited=false
    local hasMore
    function proxy:authorizedRequest(request)
        if options.publishers and request.url:find("/reader/river_stories",1,true) then
            for id in pairs(options.publishers) do
                if id:match("^%d+$") then request.body=request.body.."&feeds="..id end
            end
        end
        if options.oldest and request.body then
            request.body=request.body:gsub("order=newest","order=oldest")
        end
        -- NewsBlur reads a single publisher's filters from the URL, but
        -- reads the River page from the same form as its filters. RSS
        -- Reader splits both requests across the URL and POST body.
        if request and request.body and request.url:match("/reader/feed/%d+") then
            local sep=request.url:find("?",1,true) and "&" or "?"
            request.url=request.url..sep..request.body.."&limit=24"
            if options.background then request.url=request.url.."&dashboard=1" end
            request.method,request.body="GET",nil
        elseif request and request.body and request.url:find("/reader/river_stories",1,true) then
            local page=request.url:match("[?&]page=(%d+)")
            if page then request.body=request.body.."&page="..page end
        end
        local ok,data=client:authorizedRequest(request)
        -- A signed-out or malformed response must not become an empty unread
        -- list. A completed empty scan would discard all downloaded stories.
        if ok and type(data)=="table" and data.authenticated==false then return false,"signed out" end
        -- NewsBlur can include a plan notice alongside a valid River preview.
        -- Give RSS Reader only the returned rows and stop River pagination.
        if ok and type(data)=="table" and tostring(data.message):lower():find("premium") then
            if id~="__newsblur_all_unread__" and id~="__newsblur_all_feeds__" then return false,"premium" end
            limited=true
            data={stories=type(data.stories)=="table" and data.stories or {}}
        end
        if ok and (type(data)~="table" or type(data.stories)~="table") then
            return false,"parse"
        end
        if ok and type(data)=="table" and type(data.stories)=="table" then
            hasMore=data.has_more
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
    if not ok and (id=="__newsblur_all_unread__" or id=="__newsblur_all_feeds__")
        and tostring(result):lower():find("premium") then
        return true,{limited=true,stories={},more_stories=false}
    end
    if ok then
        -- RSS Reader's fallback chain drops an explicit false.
        if type(hasMore)=="boolean" then result.more_stories=hasMore end
        if limited then result.limited,result.more_stories=true,false end
        for _,story in ipairs(result.stories or {}) do
            story._roomImages=metadata[story.story_hash]
            if story._roomImages then story.word_count=story._roomImages.words end
        end
    end
    return ok,result
end

local function remote(src,link)
    if type(src)~="string" or src=="" then return end
    src=util.htmlEntitiesToUtf8(src):match("^%s*(.-)%s*$"):gsub("^([%a]+)://",function(s)return s:lower().."://" end)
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
    local pos=1
    while true do
        local _,last,name,quote=tag:find([=[%s([%w_:%-]+)%s*=%s*(["']?)]=],pos)
        if not last then break end
        local stop=quote=="" and tag:find("[%s>]",last+1) or tag:find(quote,last+1,true)
        if not stop then break end
        attrs[name:lower()]=tag:sub(last+1,stop-1)
        pos=stop
    end
    return attrs
end

-- Only pass a verified video ID and an optional starting time through to
-- the reader. Neither the frame nor its player scripts are ever rendered.
function Images.youtube(src)
    local link=remote(src)
    if not link then return end
    local host,path=link:match("^https?://([^/]+)/([^?#]*)")
    if not host then return end
    host=host:lower():gsub("^www%.","")
    local id
    if host=="youtu.be" then
        id=path
    elseif host=="youtube.com" or host=="youtube-nocookie.com" or host=="m.youtube.com" then
        id=path:match("^embed/([^/]+)/?$") or path:match("^v/([^/]+)/?$")
            or path:match("^shorts/([^/]+)/?$") or path:match("^live/([^/]+)/?$")
        if path=="watch" then id=link:match("[?&]v=([^&#]+)") end
    end
    if not id or #id~=11 or id:find("[^%w_%-]") then return end
    local start=link:match("[?&]start=(%d+)") or link:match("[?&]t=(%d+)s?%f[^%w]")
    return id,"https://www.youtube.com/watch?v="..id..(start and "&t="..start.."s" or "")
end

local function videoCard(id,link,title)
    local label="YouTube"
    title=util.htmlEntitiesToUtf8(title or ""):gsub("%s+"," ")
    if title:find("%S") and title:lower()~="youtube video player" then
        label=label.." · "..util.htmlEscape(title)
    end
    local anchor='<a href="'..link:gsub("&","&amp;")..'">'
    return '<figure>'..anchor..'<img src="https://i.ytimg.com/vi/'..id..'/hqdefault.jpg"></a>'
        ..'<figcaption>'..anchor..label..' ↗</a></figcaption></figure>'
end

-- Instapaper may return no article text for a saved video. The bookmark
-- URL alone is enough to build the same card as an embedded player.
function Images.instapaperBody(html,url)
    if type(html)=="string" then
        local body=html:match("<[Bb][Oo][Dd][Yy]%f[^%w][^>]*>(.-)</[Bb][Oo][Dd][Yy]%s*>") or html
        if body:find("%S") then return body end
    end
    local id,watch=Images.youtube(url)
    if id then return videoCard(id,watch) end
end

-- Extract before RSS Reader strips frames. Never keep the original player.
function Images.expandVideos(html,collect)
    if type(html)~="string" or not html:lower():find("youtu",1,true) then return html end
    local function preview(tag)
        local a=attributes(tag)
        local src=a["data-src"] or a["data-lazy-src"] or a.src or a.data
        if not src and a.videoid then src="https://youtu.be/"..a.videoid end
        local id,link=Images.youtube(src)
        if not id then return "" end
        local card=videoCard(id,link,a.title)
        if collect then collect(id,card) end
        return card
    end
    html=html:gsub("<!%-%-.-%-%->",""):gsub("<(/?)([%a%-]+)",function(s,t)return "<"..s..t:lower() end)
    html=html:gsub("<script%f[^%w][^>]*>.-</script%s*>","")
    for _,name in ipairs({"iframe","object","lite%-youtube"}) do
        local opening="<"..name.."%f[^%w%-][^>]*>"
        html=html:gsub("<"..name.."%f[^%w%-][^>]*/>",preview)
        html=html:gsub("("..opening..").-</"..name.."%s*>",preview)
        html=html:gsub(opening,preview)
    end
    return (html:gsub("<embed%f[^%w%-][^>]*>",preview))
end

-- Full-text extraction can leave out a video that was in the feed.
function Images.withFeedVideos(body,feed)
    if not feed or type(feed)~="string" or not feed:lower():find("youtu",1,true) then return body end
    local extra,seen={},{}
    Images.expandVideos(feed,function(id,card)
        if not seen[id] and not body:find(id,1,true) then
            extra[#extra+1]=card
            seen[id]=true
        end
    end)
    return body..table.concat(extra)
end

local function candidates(a,link,picture)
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
    if picture then add(picture[1]) end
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
    if picture then for _,src in ipairs(picture) do add(src) end end
    return result
end

local allowed={}
for tag in ("article section main div span p br hr blockquote pre code em i b u strong small sub sup s del ins mark ol ul li dl dt dd h1 h2 h3 h4 h5 h6 figure figcaption table caption tr th td thead tbody tfoot"):gmatch("%w+") do
    allowed[tag]=true
end

local function anchor(value)
    if value and value:match("^[%w%.:_%-]+$") then return "rr-"..value end
end

local function integer(value)
    if value and value:match("^%-?%d+$") and #value<=9 then return tonumber(value) end
end

function Images.prepare(raw,link,metadata)
    local slots,fallback,lists={},{},{}
    local picture,player,media
    local function insert(sources,alt)
        local description=""
        if alt and alt:find("%S") then
            description='<span class="image-alt">'..util.htmlEscape(util.htmlEntitiesToUtf8(alt))..'</span>'
        end
        if #sources==0 then return description end
        slots[#slots+1]=sources
        fallback[#slots]=description
        return '<img data-slot="'..#slots..'">'
    end
    local html=sanitize(Images.expandVideos(Html.normalize(raw))) or ""
    local numbered=html:find("<ol%s[^>]-start%s*=") or html:find("<li%s[^>]-value%s*=")
    local video,watch=Images.youtube(link)
    if video and not html:find(video,1,true) and not html:lower():find("<img",1,true) then
        html=html..videoCard(video,watch)
    end
    html=html:gsub("<[^>]+>",function(tag)
        local slash,name=tag:match("^<%s*(/?)%s*([%w]+)")
        if not name then return "" end
        name=name:lower()
        local attrs=slash=="" and tag:find("%s") and attributes(tag) or {}
        local target=anchor(attrs.id or (name=="a" and attrs.name))
        local id=target and ' id="'..target..'"' or ""
        if name=="a" then
            if slash=="/" then return "</a>" end
            local fragment=anchor((attrs.href or ""):match("^#(.+)$"))
            local href=fragment and "#"..fragment or remote(attrs.href,link)
            if href then return '<a href="'..href:gsub("&","&amp;")..'"'..id..'>' end
            return "<a"..id..">"
        end
        if name=="picture" then
            picture=slash=="" and {} or nil
            return ""
        elseif name=="source" and picture then
            local options=candidates(attrs,link)
            for _,src in ipairs(options) do picture[#picture+1]=src end
            return ""
        end
        -- MuPDF has no media player. Keep a poster and a link to the first
        -- usable source, without downloading the audio or video itself.
        if name=="video" or name=="audio" then
            if slash=="/" then player=nil;return "" end
            player={kind=name,title=attrs.title,poster=attrs.poster}
        end
        if player and (name=="source" or name==player.kind) then
            local src=remote(attrs.src or attrs["data-src"],link)
            local poster=""
            if player.poster then
                poster=insert(candidates({src=player.poster},link))
                player.poster=nil
            end
            if not src then return poster end
            local label=player.kind=="audio" and "Audio" or "Video"
            if player.title and player.title:find("%S") then
                label=label.." · "..util.htmlEscape(util.htmlEntitiesToUtf8(player.title))
            end
            media=media or {}
            media[src]=true
            player=nil
            return poster..'<div><a href="'..src:gsub("&","&amp;")..'">'..label..' ↗</a></div>'
        end
        -- MuPDF always starts an ordered list at 1. Supply the labels
        -- explicitly when the source specifies a different starting point.
        if numbered and (name=="ol" or name=="ul") then
            if slash=="/" then
                table.remove(lists)
            else
                lists[#lists+1]=name=="ol" and (integer(attrs.start) or 1) or false
                if name=="ol" then return '<ol class="numbered"'..id..'>' end
            end
        elseif name=="li" and slash=="" and lists[#lists] then
            local n=integer(attrs.value) or lists[#lists]
            lists[#lists]=n+1
            return '<li'..id..'>'..n..'. '
        end
        if slash=="" and name=="table" then
            local role=attrs.role
            if role=="presentation" or role=="none" then return '<table role="presentation">' end
        elseif slash=="" and (name=="th" or name=="td") then
            local spans=""
            for _,key in ipairs({"rowspan","colspan"}) do
                local count=tonumber(attrs[key])
                if count and count>=2 and count<=64 and count%1==0 then
                    spans=spans.." "..key..'="'..math.floor(count)..'"'
                end
            end
            return "<"..name..spans..">"
        end
        if allowed[name] then
            if name=="table" or name=="tr" or name=="caption" then id="" end
            return "<"..slash..name..id..">"
        end
        if name~="img" or slash=="/" then return "" end
        for _,dim in ipairs({"width","height"}) do
            local value=(attrs[dim] or ""):lower():gsub("px%s*$","")
            if value:match("^%s*[01]%s*$") then return "" end
        end
        return insert(candidates(attrs,link,picture),attrs.alt)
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
    return {html=html,slots=slots,fallback=fallback,count=#slots,loaded=0,media=media,
        links=html:find('<a href=',1,true)~=nil}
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
        if not relative then return part.fallback[tonumber(i)] or "" end
        part.loaded=part.loaded+1
        return '<img src="'..relative..'">'
    end))
end

-- An image-only page can still have a description or a media link offline.
function Images.hasContent(body,link,offline)
    if body:gsub("<[^>]*>",""):find("%S") then return true end
    local part=Images.prepare(body,link)
    if not offline and part.count>0 then return true end
    return Images.render(part,{}):gsub("<[^>]*>",""):find("%S")~=nil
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
function Images.download(part,files,paths,link,cache)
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
                if seen[item.url] and valid(item) then
                    local ok,path=pcall(require("readingroom_cache").keep,cache,item)
                    fetched[item.url]=ok and path or item.relative_src
                end
            end
        end
    end
    return true,fetched
end
return Images
