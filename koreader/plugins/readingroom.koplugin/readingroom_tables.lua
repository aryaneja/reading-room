-- Work only on the reader's allowlisted HTML. MuPDF ignores cell spans
-- and can place captions after the last cell instead of above the grid.
local Tables={}

-- Email templates use tables for page layout. Keep the content in order
-- without forcing a whole newsletter into tiny columns.
local function flatten(html)
    return (html:gsub("<(/?)t(%a+)[^>]*>",function(s,name)
        if name=="d" or name=="h" then return "<"..s.."div>" end
        return ""
    end):gsub("<(/?)caption>","<%1div>"))
end

-- Closing tags are optional for rows and cells in HTML. Supply them before
-- measuring the grid so a compact table doesn't collapse into one column.
local function closeCells(body)
    local row,cell=false,nil
    local function finish(withRow)
        local suffix=cell and "</"..cell..">" or ""
        cell=nil
        if withRow and row then row=false; suffix=suffix.."</tr>" end
        return suffix
    end
    local result=body:gsub("<(/?)(t%a+)([^>]*)>",function(s,name,attrs)
        if name=="td" or name=="th" then
            if s=="/" then return finish(false) end
            local prefix=finish(false)
            cell=name
            if not row then row=true;prefix=prefix.."<tr>" end
            return prefix.."<"..name..attrs..">"
        elseif name=="tr" then
            local prefix=finish(true)
            row=s==""
            return prefix..(row and "<tr>" or "")
        end
        return finish(true).."<"..s..name..attrs..">"
    end)
    return result..finish(true)
end

local function grid(body,em)
    local caption=body:match("<caption>(.-)</caption>")
    local prefix=""
    if caption then
        prefix='<div class="table-title">'..caption..'</div>'
        body=body:gsub("<caption>.-</caption>","")
    end
    local rows,widths,occupied={},{},{}
    local _,expected=body:gsub("<t[dh]%f[^%w][^>]*>","")
    local _,closed=body:gsub("</t[dh]>","")
    local _,starts=body:gsub("<tr>","")
    local _,ends=body:gsub("</tr>","")
    if expected~=closed or starts~=ends or starts==0 then body=closeCells(body) end
    local parsed=0
    local stacked=false
    for source in body:gmatch("<tr>(.-)</tr>") do
        local row={header=true}
        local col=1
        for kind,attr,value in source:gmatch("<t([dh])%f[^%w]([^>]*)>(.-)</t[dh]>") do
            parsed=parsed+1
            while (occupied[col] or 0)>#rows do col=col+1 end
            local across=tonumber(attr:match('colspan="(%d+)"')) or 1
            local down=tonumber(attr:match('rowspan="(%d+)"')) or 1
            if across>1 or down>1 then stacked=true end
            if down>1 then
                for i=col,col+across-1 do occupied[i]=#rows+down end
            end
            local plain=value:gsub("<[^>]*>"," "):gsub("&[%w#]+;","x")
            local longest=0
            for word in plain:gmatch("%S+") do longest=math.max(longest,#word) end
            widths[col]=math.max(widths[col] or 0,3.8,1.2+.56*longest)
            if kind=="d" then row.header=false end
            if value:find("<img ",1,true) or #plain>160 then stacked=true end
            row[#row+1]={col=col,span=across,html=value}
            col=col+across
        end
        if #row>0 then rows[#rows+1]=row end
    end
    local width=0
    for _,size in pairs(widths) do width=width+size end
    if #rows==0 or parsed~=expected then return prefix..flatten(body) end
    if #widths==1 and not stacked then return prefix..flatten(body) end
    if not stacked and #widths<=5 and width*.88<=em then
        return prefix.."<table>"..body.."</table>"
    end
    -- For wide tables, repeat short column headings next to the values.
    -- Keep long, linked or multi-level headers in the document only once.
    local headings={}
    local out={prefix}
    for index,row in ipairs(rows) do
        local header=index==1 and row.header and #rows>1 and not rows[2].header
        for _,cell in ipairs(row) do
            if #cell.html>100 or cell.html:find("<[ai]") then header=false end
        end
        if not header then out[#out+1]='<div class="record">' end
        for _,cell in ipairs(row) do
            if header then
                for i=cell.col,cell.col+cell.span-1 do headings[i]=cell.html:gsub("<[^>]+>","") end
            else
                local labels={}
                for i=cell.col,cell.col+cell.span-1 do
                    local h=headings[i]
                    if h and h:find("%S") and h~=labels[#labels] then labels[#labels+1]=h end
                end
                local label=#labels>0 and '<b>'..table.concat(labels," / ")..'</b>  ' or ""
                out[#out+1]='<div>'..label..cell.html..'</div>'
            end
        end
        if not header then out[#out+1]='</div>' end
    end
    return table.concat(out)
end

function Tables.render(html,em)
    if not html:find("<table",1,true) then return html end
    local out,stack,start={},{},1
    for pos,slash,attrs,after in html:gmatch("()<(/?)table([^>]*)>()") do
        local current=stack[#stack]
        local content=html:sub(start,pos-1)
        if slash=="" then
            if current then current.layout=true end
            stack[#stack+1]={layout=attrs~=""}
        elseif current then
            stack[#stack]=nil
        end
        if not current then out[#out+1]=content
        elseif current.layout then out[#out+1]=flatten(content)
        else out[#out+1]=grid(content,em) end
        start=after
    end
    local tail=html:sub(start)
    out[#out+1]=#stack==0 and tail or flatten(tail)
    return table.concat(out)
end
return Tables
