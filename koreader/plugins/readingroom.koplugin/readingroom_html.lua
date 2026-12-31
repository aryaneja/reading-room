-- Normalize article fragments before the RSS sanitizer and our tag allowlist.
-- Do not interpret a comparison sign in prose as the start of a tag.
local Html={}
local empty={area=true,base=true,br=true,col=true,embed=true,hr=true,img=true,
    input=true,link=true,meta=true,param=true,source=true,track=true,wbr=true}
local skip={script=true,style=true,template=true,head=true,noscript=true}

-- MuPDF ignores overflow-wrap. Add break opportunities to long ASCII
-- runs in text only, leaving URLs in attributes and UTF-8 sequences intact.
local chunk=string.rep(".",16)
local function breakRun(run)
    if #run<=24 then return run end
    return run:sub(1,-2):gsub(chunk,"%0&#8203;")..run:sub(-1)
end

local function prose(s)
    s=s:gsub("<","&lt;")
    -- The upstream filter removes strings resembling event attributes even
    -- in code examples. Keep the visible equals sign in text nodes.
    s=s:gsub("(%s+on[%w_%-]+%s*)=","%1&#61;")
    if #s>24 then s=s:gsub("[!-~]+",function(word)
        if #word>24 then return (word:gsub("[^&;]+",breakRun)) end
    end) end
    return s
end

-- Find the closing bracket outside quotes. Normalize quoted brackets so
-- later tag operations can safely use <...> boundaries.
local function tagEnd(html,pos)
    while true do
        local i=html:find([=[["'<>]]=],pos)
        if not i then return end
        local c=html:sub(i,i)
        if c==">" then return i end
        if c=="<" then return end
        local close=html:find(c,i+1,true)
        if not close then return end
        pos=close+1
    end
end

function Html.normalize(html)
    if type(html)~="string" then return "" end
    html=html:gsub("<!%-%-.-%-%->",""):gsub("<![Dd][Oo][Cc][Tt][Yy][Pp][Ee][^>]*>","")
    local out,pos,hidden,depth={},1,nil,0
    while pos<=#html do
        local first,last,slash,name=html:find("<(/?)([%a][%w:%-]*)",pos)
        if not first then
            if not hidden then out[#out+1]=prose(html:sub(pos)) end
            break
        end
        if not hidden and first>pos then out[#out+1]=prose(html:sub(pos,first-1)) end
        local finish=tagEnd(html,last+1)
        name=name:lower()
        if not finish then
            if not hidden then out[#out+1]="&lt;" end
            pos=first+1
        else
            local attrs=html:sub(last+1,finish-1):gsub("<","&lt;"):gsub(">","&gt;")
            pos=finish+1
            local single=empty[name] or attrs:match("/%s*$")
            if skip[name] and slash=="" and not single then
                local _,endpos=html:find("</"..name:gsub("%a",function(c)return "["..c..c:upper().."]" end).."%s*>",pos)
                pos=endpos and endpos+1 or #html+1
            elseif hidden then
                if name==hidden then
                    if slash=="/" then depth=depth-1 elseif not single then depth=depth+1 end
                    if depth==0 then hidden=nil end
                end
            elseif slash=="" and attrs~="" and Html.hidden(attrs) then
                if not single then hidden,depth=name,1 end
            else
                out[#out+1]="<"..slash..name..attrs..">"
            end
        end
    end
    return table.concat(out)
end

function Html.hidden(attrs)
    local s=attrs:lower()
    if not (s:find("hidden",1,true) or s:find("display",1,true)) then return false end
    local style=s:match([=[%sstyle%s*=%s*"(.-)"]=]) or s:match("%sstyle%s*=%s*'(.-)'")
    if style and style:match("display%s*:%s*none") then return true end
    s=s:gsub('"[^"]*"',""):gsub("'[^']*'","")
    return (s.." "):find("%shidden[%s=/]")~=nil
end

return Html
