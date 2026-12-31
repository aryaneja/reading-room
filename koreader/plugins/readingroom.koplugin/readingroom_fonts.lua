-- Use available Kindle faces. Never ship a copy of a device font.
local Fonts = {}
local names = {
    "Bookerly", "Amazon Ember", "Caecilia", "Baskerville", "Palatino",
    "Helvetica", "Futura", "OpenDyslexic", "Georgia", "Noto Serif", "Noto Sans",
}
local fallbacks = {
    {name="Noto Serif",face="NotoSerif-Regular.ttf",css="serif"},
    {name="Noto Sans",face="NotoSans-Regular.ttf",css="sans-serif"},
    {name="Mono",face="DroidSansMono.ttf",css="monospace"},
}

local function match(path)
    local file=path:match("([^/]+)$")
    local stem,ext=file:lower():match("^(.+)%.(%w+)$")
    if ext~="ttf" and ext~="otf" then return end
    local key=stem:gsub("[^a-z]","")
    if key:find("cond") or key:find("heavy") or key:find("display") or key:find("narrow") then return end
    for _,name in ipairs(names) do
        local prefix=name:lower():gsub(" ","")
        if key:sub(1,#prefix)==prefix then
            local suffix=key:sub(#prefix+1):gsub("^lt",""):gsub("^linotype","")
            local italic=suffix:find("italic") or suffix:find("oblique")
            local bold=suffix:find("bold")
            suffix=suffix:gsub("regular",""):gsub("italic",""):gsub("oblique","")
                :gsub("medium",""):gsub("bold",""):gsub("roman",""):gsub("book","")
            if suffix=="" then
                return name,(bold and 1 or 0)+(italic and 2 or 0),file
            end
        end
    end
end

function Fonts.list()
    local list,added={},{}
    local system=require("fontlist")
    if system.browserFont then
        for _,name in ipairs(names) do
            if not name:find("^Noto") and system.browserFont(name) then
                list[#list+1]={name=name,face=name,css='"'..name..'"'}
            end
        end
    else
        local found={}
        for _,path in ipairs(system:getFontList()) do
            local name,style,file=match(path)
            if name then
                local item=found[name] or {name=name,variants={}}
                found[name]=item
                if not item.variants[style] then
                    item.variants[style]=path
                    if style==0 then item.face=file end
                end
            end
        end
        for _,name in ipairs(names) do
            local item=found[name]
            if item and item.face and #list<9 then
                list[#list+1]=item
                added[name]=true
            end
        end
    end
    for _,item in ipairs(fallbacks) do
        if #list>=9 then break end
        if not added[item.name] then list[#list+1]=item end
    end
    return list
end

-- MuPDF resolves CSS and image URLs relative to the same document directory.
-- Stage only the chosen family in the device's local RSS cache.
local function stage(path,base,filename)
    local lfs=require("libs/libkoreader-lfs")
    local target=base.."/"..filename
    local size=lfs.attributes(path,"size")
    if not size or size==0 then return false end
    if lfs.attributes(target,"size")==size and
        lfs.attributes(target,"modification")>=lfs.attributes(path,"modification") then return true end
    local temp=target..".tmp"
    if require("ffi/util").copyFile(path,temp) or lfs.attributes(temp,"size")~=size then
        os.remove(temp)
        return false
    end
    return os.rename(temp,target)
end

function Fonts.style(item,base)
    if item.css then return "",item.css end
    if not base then return nil end
    local declarations={}
    for i=0,3 do
        local path=item.variants[i]
        if path then
            local filename="rr_"..item.name:gsub(" ","")..i.."."..path:match("%.(%w+)$")
            if stage(path,base,filename) then
                declarations[#declarations+1]=string.format(
                    '@font-face {font-family:RoomFace;src:url("%s");font-weight:%s;font-style:%s;}',
                    filename,i%2==1 and "bold" or "normal",i>=2 and "italic" or "normal")
            elseif i==0 then return nil end
        end
    end
    return table.concat(declarations,"\n"),"RoomFace"
end
return Fonts
