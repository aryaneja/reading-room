-- MuPDF selects a regular or bold face for static fonts. On Paperwhite,
-- thicken the strokes on the rendered grayscale page instead, so the
-- intermediate steps have distinct weights without changing line breaks.
local BB=require("ffi/blitbuffer")
local Weight={}

local function thicken(dst,src,lines,level)
    local w,h=src:getWidth(),src:getHeight()
    local floor,ceil,min,max=math.floor,math.ceil,math.min,math.max
    -- Use the unmodified copy for all samples, even where text boxes overlap.
    for _,line in ipairs(lines) do
        local left=max(1,floor(line.x0)-1)
        local right=min(w-2,ceil(line.x1))
        local top=max(1,floor(line.y0)-1)
        local bottom=min(h-2,ceil(line.y1))
        for y=top,bottom do
            local above,row,below=src:getPixelP(0,y-1),src:getPixelP(0,y),src:getPixelP(0,y+1)
            local out=dst:getPixelP(0,y)
            for x=left,right do
                local value=row[x].a
                local edge=min(row[x-1].a,row[x+1].a,above[x].a,below[x].a)
                if edge<value then out[x].a=value-floor((value-edge)*level/5+.5) end
            end
        end
    end
end

function Weight.apply(box,level)
    if box.setStrokeLevel then return box:setStrokeLevel(level) end
    if box.bb and box.inkPage==box.page_number then
        if box.inkLevel==level then return end
        box:freeBb() -- Repaint only this page from the existing document.
    end
    box.inkPage=nil
    if level==0 then return end
    box:_render()
    local bb=box.bb
    if not bb or not bb.getType or bb:getType()~=BB.TYPE_BB8 or bb:getRotation()~=0 then return end
    if not box.page_boxes then
        local page=box.document:openPage(box.page_number)
        local ok,lines=pcall(page.getPageText,page)
        page:close()
        if not ok or not lines then return end
        box.page_boxes=lines
    end
    local original=bb:copy()
    local ok=pcall(thicken,bb,original,box.page_boxes,level)
    original:free()
    if not ok then box:freeBb(); return end
    box.inkPage,box.inkLevel=box.page_number,level
end

return Weight
