local Device=require("device")
local DeviceDefaults={}

-- Use the same levels, conversion and resume state as KOReader's frontlight
-- panel. Warmth has a native device scale and a separate 0–100 API scale.
function DeviceDefaults.lights()
    local rows={}
    if not (Device.hasFrontlight and Device:hasFrontlight()) then return rows end
    local power=Device:getPowerDevice()
    if not power then return rows end
    rows[1]={title="Brightness",min=power.fl_min,max=power.fl_max,
        value=power:frontlightIntensity(),set=function(level)
            if level==power.fl_min then
                power:turnOffFrontlight()
            else
                power:setIntensity(level)
            end
            power:updateResumeFrontlightState()
        end}
    local warmth=Device.hasNaturalLight and Device:hasNaturalLight() and power:frontlightWarmth()
    if type(warmth)=="number" then
        rows[2]={title="Warmth",min=power.fl_warmth_min,max=power.fl_warmth_max,
            value=power:toNativeWarmth(warmth),set=function(level)
                power:setWarmth(power:fromNativeWarmth(level))
            end}
    end
    return rows
end

function DeviceDefaults.openBrowser(reader,link)
    if not link:match("^https?://") or link:find("%c") then return false end
    if Device.canOpenLink and Device:canOpenLink() then
        return Device:openLink(link)~=false
    end
    local file=os.getenv("READING_ROOM_BROWSER")
    if not file or not file:match("^/tmp/readingroom%.%w+$") then return false end
    local out=io.open(file,"w")
    if not out then return false end
    local ok=out:write(link,"\n")
    if not out:close() or not ok then return false end
    local owner=reader.browser.owner
    while reader do
        reader:close()
        reader=reader.browser.parent
    end
    if owner.active then owner.active:close() end
    owner.ui:onClose()
    require("ui/uimanager"):quit()
    return true
end

-- Use files exposed by the Kindle itself. Do not alter Amazon's sleep handler.
function DeviceDefaults.configure()
    if not Device.isKindle or not Device:isKindle() then return end
    local settings=G_reader_settings
    if settings:readSetting("readingroom_sleep_checked") then return end
    local mode=settings:readSetting("screensaver_type")
    if (mode and mode~="disable") or settings:readSetting("screensaver_message") or settings:readSetting("screensaver_dir")
        or settings:readSetting("screensaver_show_message")==false then return end
    local lfs=require("libs/libkoreader-lfs")
    for _,dir in ipairs({"/usr/share/blanket/screensaver","/usr/share/blanket/screensavers","/opt/amazon/screen_saver"}) do
        if lfs.attributes(dir,"mode")=="directory" then
            local ok,found=pcall(function()
                for file in lfs.dir(dir) do
                    if file:lower():match("%.png$") or file:lower():match("%.jpe?g$") then return true end
                end
            end)
            if ok and found then
                settings:saveSetting("screensaver_dir",dir)
                settings:saveSetting("screensaver_type","random_image")
                settings:saveSetting("screensaver_show_message",false)
                settings:saveSetting("readingroom_sleep_checked",true)
                return
            end
        end
    end
end
return DeviceDefaults
