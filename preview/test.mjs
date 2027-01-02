import assert from 'node:assert/strict'
import fengari from 'fengari-web'
import {source, modules} from './source.mjs'

const boot = fengari.load(source(), 'reading-room')
for (const [width,height] of [[1264,1680],[1680,1264],[758,1024]]) {
  let labels, content, size, page, hasPicture, styles, icons, menu
  let layouts=0,weight,headline,publication
  const host = {
    measure: (text,face,sz,limit) => Math.min(text.length*sz*.53,limit ?? width),
    text: text => labels.push(text),
    headline(title,publisher){headline=title;publication=publisher},
    rect(x,y,w,h) {
      assert(x>=0 && y>=0 && x+w<=width+1 && y+h<=height+1)
    },
    border(){}, icon:name=>icons.push(name), notice:assert.fail,
    dialog:(title,rows)=>menu=rows.split("\n"),
    layout(html,css,font) {
      layouts++
      content=html
      styles=css
      size=font
      hasPicture=html.includes('src="rail.svg"')
      return html.includes('Breakfast at the border') ? 3 : 1
    },
    page(x,y,n,bold) { page=n; weight=bold }
  }
  const dispatch=boot(host,width,height)
  const scale=Math.min(width/1000,height/880)
  const w=width/scale,h=height/scale,body=h-220,row=body/Math.floor(body/64)
  const col=Math.min(425,Math.round(w*.34))
  function send(action,x=0,y=0,dir) {
    labels=[]; icons=[]; menu=null
    return dispatch(action,['choose','adjacent'].includes(action)?x:x*scale,y*scale,dir)
  }
  const tap=(x,y)=>send('tap',x,y)
  const choose=n=>send('choose',n)
  const storyStep=step=>tap(w*(step>0 ? .935 : .81),h-46)
  const publisher=i=>tap(60,148+row*(i+.5))
  assert.equal(send('paint'),'news')
  assert(labels.includes('The return of the night train'))
  assert(labels.includes('1 min') && !labels.some(t=>t.includes('departure board') || t==='Leah West'))
  assert(icons.includes('./reload.svg') && icons.includes('./icons/appbar.menu.svg'))
  assert(!labels.includes('Home') && !labels.includes('Refresh') && !labels.includes('Hold a headline for options'))
  tap(w-48,40)
  assert(labels.includes('The return of the night train'))
  tap(w-30,112)
  assert(labels.includes('The return of the night train'))
  tap(w-112,112)
  assert(!labels.includes("The Observer's Post"))
  assert(!labels.includes('Culture'))
  tap(col-25,112)
  assert(labels.includes("The Observer's Post"))
  if(width<height) assert(labels.includes('Culture'))
  tap(col-113,112)
  assert(!labels.includes("The Observer's Post"))
  publisher(1)
  assert(!labels.includes('Morning Edition'))
  tap(col-25,112)
  assert(!labels.includes('Morning Edition'))
  publisher(1)
  tap(col-113,112)
  publisher(3)
  assert(labels.includes('The curious economics of a corner shop'))
  publisher(4)
  tap(w-90,200)
  tap(.07*w,h-46)
  assert(labels.filter(l=>l==='Weekend Review').length===2)
  tap(col-25,112)
  assert(labels.filter(l=>l==='Weekend Review').length===3)
  tap(col-113,112)
  publisher(2)
  assert.equal(tap(w-90,200),'article')
  assert.equal(headline,'The return of the night train')
  assert.equal(publication,'The City Desk')
  assert(labels.includes(publication) && labels.some(t=>/^([01]\d|2[0-3]):[0-5]\d$/.test(t)))
  assert(!content.includes(headline))
  assert(hasPicture && !content.includes('Breakfast at the border'))
  assert(icons.includes('./icons/article.svg'))
  assert(icons.includes('./icons/more.svg') && !icons.includes('./instapaper.png'))
  tap(.65*w,h-37)
  assert.deepEqual(menu,['Mark as unread','Save to Instapaper'])
  choose(1)
  tap(.65*w,h-37)
  assert.equal(menu[0],'Mark as read')
  choose(1)
  assert.equal(icons.filter(icon=>icon.endsWith('/chevron.left.svg')).length,1)
  assert(!icons.some(icon=>/picture|contents|chevron\.right/.test(icon)))
  assert.equal(tap(.215*w,h-46),'full')
  assert(icons.includes('./icons/article.fill.svg'))
  assert(hasPicture && content.includes('Breakfast at the border'))
  const before=size
  send('swipe',500,300,'west')
  assert.equal(page,2)
  const originalLayouts=layouts
  tap(.5*w,h/2)
  assert(!icons.length && labels.includes('2 / 3') && labels.includes('The City Desk'))
  assert(labels.includes(headline+' ↗') && labels.some(t=>/^\d\d:\d\d$/.test(t)))
  tap(.5*w,h/2)
  assert.equal(layouts,originalLayouts)
  const start=Math.max(44,w*.35-450)+174,span=698/3,firstRow=h-382
  const popup=()=>tap(w*.315,h-46)
  popup()
  assert(labels.includes('Typeface') && labels.includes('Bold') && labels.includes('2 / 3'))
  assert(['Brightness','Warmth','Dark mode'].every(label=>labels.includes(label)))
  assert.equal(layouts,originalLayouts)
  tap(w*.9,30) // Outside dismisses without following the tap through.
  assert.equal(page,2)
  assert(!labels.includes('Typeface'))
  popup()
  for(const step of [1,2,3,4,5,0,3]){
    tap(start+(step+.5)*span/2,firstRow+156)
    assert.equal(weight,step)
    assert.equal(page,2)
    assert.equal(layouts,originalLayouts)
  }
  popup()
  assert.equal(layouts,originalLayouts)
  assert.equal(page,2)
  popup()
  tap(start+span*1.5,firstRow)
  assert(styles.includes('font-family:sans-serif;'))
  tap(start+span*2.5,firstRow)
  assert(styles.includes('font-family:monospace;'))
  tap(start+span*2.5,firstRow+234)
  assert(styles.includes('line-height:1.62;'))
  tap(start+span*2.5,firstRow+78)
  assert(size>before)
  popup()
  assert(!labels.includes('Typeface'))
  assert.equal(layouts,originalLayouts+4)
  assert.equal(page,2)
  tap(w*.50,h-37)
  assert(menu.includes("Beginning"))
  send("back")
  assert.equal(page,2)
  tap(w*.20,50)
  assert.equal(page,1)
  assert(['chevron.first','chevron.last'].every(name=>icons.includes('./icons/'+name+'.svg')))
  const first=content
  storyStep(-1)
  assert.equal(content,first)
  assert.equal(storyStep(1),'full')
  assert(headline.includes('What makes a library'))
  assert(styles.includes('font-family:monospace;') && size>before && weight===3)
  storyStep(-1)
  assert.equal(content,first)
  for(let i=2;i<=15;i++){
    const old=content
    assert.equal(storyStep(1),'full')
    assert.notEqual(content,old)
  }
  assert(headline.includes('oldest bridge'))
  const last=content
  storyStep(1)
  assert.equal(content,last)
  storyStep(-1)
  assert(headline.includes('art of repairing'))
  assert.equal(tap(.07*w,h-46),'news')
  assert(labels.includes(Math.ceil(14/Math.floor(body/108))+' / '+Math.ceil(15/Math.floor(body/108))))
  assert.equal(tap(45,45),'news')
  assert(menu[0].includes('art of repairing') && menu.includes('Back to Kindle'))
  assert(!menu.includes('History') && !menu.includes('Files'))
  send('back')
  assert.equal(tap(w*.62,40),'instapaper')
  assert(labels.includes('Unread') && labels.includes('Archive') && labels.includes('Long reads'))
  assert.equal(labels.filter(l=>l==='Unread').length,1)
  const collection=i=>tap(60,80+(i+.5)*(h-152)/Math.floor((h-152)/64))
  collection(2)
  assert(labels.includes('Why the oldest bridge still moves'))
  collection(5)
  assert(labels.includes('In praise of a very slow walk'))
  collection(0)
  assert(labels.includes('2 min') && !labels.some(t=>t.includes('A sleeper service')))
  assert.equal(tap(w-90,145),'saved')
  assert.equal(publication,'waypoints.example')
  assert.equal(headline,'The return of the night train')
  assert(hasPicture && content.includes('Breakfast at the border') && !content.includes('<title>'))
  assert(!['chevron.first','chevron.last','more'].some(name=>icons.includes('./icons/'+name+'.svg')))
  assert(['star.empty','delete','archive'].every(name=>icons.includes('./icons/'+name+'.svg')))
  assert(!['Stories','Images','Previous story','Next story','Feed','More'].some(t=>labels.includes(t)))
  tap(w*.21,h-46)
  assert(icons.includes('./icons/star.full.svg'))
  assert(icons.includes('./icons/chevron.left.svg') && weight===3)
  const savedLayouts=layouts
  popup()
  send('back')
  assert.equal(layouts,savedLayouts)
  assert(!labels.includes('Typeface'))
  tap(w*.6,h/2)
  assert.equal(page,2)
  send('adjacent',1)
  assert(headline.includes('library feel') && page===2)
  send('adjacent',-1)
  assert(headline.includes('night train') && page===2)
  assert.equal(tap(w*.07,h-46),'instapaper')
  assert.equal(tap(w*.34,40),'news')
  tap(45,45)
  assert(menu[0].includes('night train'))
  assert.equal(choose(1),'saved')
  assert.equal(page,2)
  tap(w*.74,h-46)
  assert.deepEqual(menu,['Cancel','Delete'])
  assert.equal(choose(1),'saved')
  assert.equal(page,2)
  send('back')
  collection(1)
  assert(labels.includes('The return of the night train'))
  collection(0)
  send('hold',w-90,145)
  assert.deepEqual(menu,['Archive','Delete…'])
  send('back')
  assert.equal(tap(w-90,145),'saved')
  assert.equal(tap(w*.925,h-46),'instapaper')
  assert(!labels.includes('The return of the night train'))
  collection(2)
  assert(labels.includes('The return of the night train'))
  assert.equal(tap(w-90,145),'saved')
  assert(headline.includes('night train'))
  assert.equal(tap(w*.925,h-46),'saved')
  tap(w*.74,h-46)
  assert.deepEqual(menu,['Cancel','Delete'])
  assert.equal(choose(2),'instapaper')
  assert(!labels.includes('The return of the night train'))
  assert.equal(tap(w*.34,40),'news')
  send('hold',w-90,200)
  assert(menu.includes('Read') && menu.some(entry=>entry.startsWith('Mark as ')))
  choose(2)
  // Jump straight into the last item of a batch. Reading it shifts
  // the start of the next batch in NewsBlur's unread-only results.
  const fresh=boot(host,width,height)
  fresh('paint')
  const rows=Math.floor(body/108)
  for(let i=0;i<Math.floor(9/rows);i++)fresh('swipe',width*.8,height*.5,'west')
  fresh('tap',width*.8,(148+(9%rows+.5)*body/rows)*scale)
  assert(headline.includes('very slow walk'))
  fresh('tap',width-60*scale,height-38*scale)
  assert(headline.includes('How to move a museum'))
  fresh('tap',width*.755,height-38*scale)
  assert(headline.includes('very slow walk'))
  console.log('Passed',width,height)
}

// Detect the fonts exposed by the host without requiring them in CI.
let style,header,buttons=[]
const choices=boot({
  hasFont:name=>['Bookerly','Amazon Ember','Caecilia','Palatino','Futura'].includes(name),
  measure:()=>30,text:t=>buttons.push(t),rect(){},icon(){},page(){},
  notice:assert.fail,layout(html,css){header=html;style=css;return 1}
},1264,1680)
choices('paint')
choices('full')
assert(header.includes('src="rail.svg"') && style.includes('font-family:"Bookerly"'))
choices('tap',455,1620)
assert(['Bookerly','Caecilia','Amazon Ember','Palatino'].every(name=>buttons.includes(name)))
choices('tap',425,1680-(400+78)*1.264)
assert(style.includes('font-family:"Palatino"'))
choices('back')
choices('tap',1180,1630)
assert(style.includes('font-family:"Palatino"'))

// Use a tiny grayscale page to exercise the native stroke expansion path.
// Only pixels in the text bounds may change. A redraw must not add more ink.
fengari.load(modules()+String.raw`
package.loaded["ffi/blitbuffer"]={TYPE_BB8=1}
local weight=require("readingroom_weight")
local function buffer()
    local b={}
    for y=0,8 do
        b[y]={}
        for x=0,8 do b[y][x]={a=x==3 and 0 or 255} end
    end
    function b:getType() return 1 end
    function b:getWidth() return 9 end
    function b:getHeight() return 9 end
    function b:getRotation() return 0 end
    function b:getPixelP(x,y) assert(x==0); return self[y] end
    function b:copy() return buffer() end
    function b:free() end
    return b
end
local renders=0
local box={page_number=1,page_boxes={{x0=-10,x1=99,y0=-5,y1=4}}}
function box:_render() if not self.bb then renders=renders+1; self.bb=buffer() end end
function box:freeBb() self.bb=nil end
for _,step in ipairs({0,1,2,3,4,5,3,0}) do
    weight.apply(box,step)
    box:_render()
    local count=renders
    weight.apply(box,step)
    assert(count==renders)
    assert(box.bb[2][2].a==255-step*51 and box.bb[2][4].a==255-step*51)
    assert(box.bb[2][3].a==0 and box.bb[7][2].a==255)
end
`,'weights')()
console.log('Passed six native ink levels, clipping and repeated paints')

// Run the shared Lua media logic with simulated downloads and no network.
fengari.load(modules()+String.raw`
local m=package.loaded
m.fontlist={getFontList=function()return {
    'Bookerly-Regular.ttf','Bookerly-Bold.ttf','Bookerly-BoldItalic.ttf',
    'Amazon-Ember-Regular.ttf','Caecilia_LT_65_Medium.ttf',
    'Helvetica_LT_65_Medium.ttf','Futura-Medium.ttf','Amazon-Ember-Heavy.ttf'
}end}
local families=require("readingroom_fonts").list()
assert(families[1].name=="Bookerly" and families[1].variants[3]=="Bookerly-BoldItalic.ttf")
assert(families[2].name=="Amazon Ember" and families[3].name=="Caecilia")
assert(families[4].name=="Helvetica" and families[5].name=="Futura")
local calls=0
local good="https://news.invalid/good"
local bad="https://news.invalid/bad"
m.rssreader_html_resources={downloadAndRewrite=function(html)
    calls=calls+1
    if calls==1 then
        assert(html:find(good,1,true) and html:find(bad,1,true))
        return html,{downloads={{url=good,relative_src="local.png"}}}
    end
    assert(not html:find(good,1,true))
    return html,{downloads={}}
end}
m['socket.url']={absolute=function(_,src)return 'https://news.invalid'..src end}
m.util={htmlEntitiesToUtf8=function(s)return s end}
m.rssreader_html_sanitizer={sanitize=function(s)return s end}
local images=require("readingroom_images")
local part=images.prepare([[
    <img width="1" height="1" src="/tracking">
    <img src="file:///foo"><img src="http://127.0.0.1/a"><img src="data:image/jpeg;base64,abc">
    <img srcset="/small 320w, /good 1200w" src="/fallback">
    <img DATA-SRC="//news.invalid/bad">
]],"https://news.invalid/post")
assert(part.count==2)
local ok,files=images.download(part,{},{{},{}},nil)
assert(ok and calls==2)
local html=images.render(part,files)
assert(html:find("local.png",1,true) and not html:find("https:") and part.loaded==1)
local client={}
function client:authorizedRequest()
    return true,{stories={{story_hash="one",image_urls={good}}}}
end
function client:fetchStories()
    self:authorizedRequest()
    return true,{stories={{story_hash="one"}}}
end
local _,result=images.fetchStories(client,"1",{})
local fromMetadata=images.prepare("<p>Text</p>",nil,result.stories[1]._roomImages)
assert(images.render(fromMetadata,files):find("local.png",1,true))
`, 'media-tests')()
console.log('Passed font detection, automatic images, partial retry and metadata fallback')

// Control completion order to exercise real navigation with delayed responses.
// The fixture deliberately limits API pages to two articles.
fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local plugin=require("fixtures").instapaper
local ui=m["ui/uimanager"]
local list,body=plugin.apiListBookmarks,plugin.apiGetArticleHtml
local lists,opens,queue=0,0,{}
function plugin:apiListBookmarks(folder,limit,offset)
    lists=lists+1
    return list(self,folder,2,offset)
end
function plugin:apiGetArticleHtml(b)
    opens=opens+1
    return body(self,b)
end
m.readingroom_job=function(work,finish)
    table.insert(queue,function() finish(work()) end)
end
local function nextJob(index) table.remove(queue,index or 1)() end
local function tap(x,y) return dispatch(nil,"tap",x,y) end
local function top() return ui:getTopmostVisibleWidget() end
assert(dispatch(nil,"paint")=="news")
assert(tap(610,40)=="instapaper")
local view=top()
view:select("archive")
nextJob(2)
nextJob()
nextJob()
assert(view.state.id=="archive" and #view.state.stories==2 and #queue==0)
view:select("unread")
nextJob()
view:select("archive")
view:select("unread")
assert(lists==3 and #queue==0)
view:article(2)
view:article(2)
assert(#queue==1)
nextJob()
assert(top().index==2)
dispatch(nil,"adjacent",1)
nextJob()
nextJob()
assert(top().index==3 and lists==4 and opens==2)
dispatch(nil,"adjacent",-1)
assert(top().index==2 and opens==2 and #queue==0)
tap(70,1290)
tap(340,40)
tap(610,40)
top():article(2)
assert(top().index==2 and opens==2 and lists==4)
-- Back during an archive must still refresh the list when the request finishes.
local archived=top().story.bookmark.bookmark_id
tap(925,1290)
tap(925,1290)
assert(#queue==1)
tap(70,1290)
view=top()
nextJob()
assert(#queue==0 and lists==4)
assert(top()==view and #view.state.stories==3)
for _,s in ipairs(view.state.stories) do assert(s.bookmark.bookmark_id~=archived) end
view:refresh()
nextJob()
nextJob()
view:article(2)
tap(340,40)
nextJob()
assert(top().section=="newsblur" and #queue==0)
-- A confirmed change after leaving Instapaper updates that account's cache.
tap(610,40)
view=top()
local target=view.state.stories[1]
view:manage(target,"archive")
tap(340,40)
nextJob()
assert(top().section=="newsblur" and not view.state.seen[tostring(target.bookmark.bookmark_id)])
plugin.oauth_token="different-sample"
dispatch(nil,"paint")
tap(610,40)
assert(top().cache~=view.cache and #top().state.stories==0)
`, 'instapaper-cache')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>3})
console.log('Passed delayed folder responses, pagination, cache reuse, close and account change')

// A publication preference survives a restart and follows the actual story
// in All unread. The next publisher and Instapaper must be independent.
const savedModes=new Map()
const modeHost={
  measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>2,
  preference:key=>savedModes.get(key),savePreference:(key,value)=>savedModes.set(key,value)
}
let session=boot(modeHost,1000,1330)
session('paint')
assert.equal(session('article'),'article')
assert.equal(session('tap',215,1280),'full')
assert.equal(savedModes.get('readingroom_full_text_1'),true)
session=boot(modeHost,1000,1330)
session('paint')
session('tap',85,176) // All unread
assert.equal(session('tap',700,210),'full')
assert.equal(session('tap',925,1280),'article')
assert.equal(session('tap',755,1280),'full')
assert.equal(session('tap',215,1280),'article')
assert.equal(session('tap',925,1280),'article')
assert.equal(session('tap',755,1280),'article')
assert.equal(savedModes.get('readingroom_full_text_1'),false)
assert(!savedModes.has('readingroom_full_text_2'))
session=boot(modeHost,1000,1330)
session('paint')
assert.equal(session('article'),'article')
console.log('Passed publication preferences across restarts, mixed feeds and cached articles')

// An offline or failed extraction should leave the feed and its images
// usable. Simulate reconnection, a failed response and manual retry.
fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local client=require("fixtures")
local ui=m["ui/uimanager"]
local network=m["ui/network/manager"]
local original=client.authorizedRequest
local requests,online=0,false
function network:isConnected() return online end
function client:authorizedRequest(opts)
    requests=requests+1
    return true,{failed=true}
end
G_reader_settings:saveSetting("readingroom_full_text_1",true)
assert(dispatch(nil,"article")=="article")
local reader=ui:getTopmostVisibleWidget()
assert(requests==0 and reader.waitingForNetwork)
online=true
reader:onNetworkConnected()
assert(requests==1 and reader.parts.feed.loaded==1 and reader.mode=="feed")
assert(G_reader_settings:readSetting(reader.modeKey))
client.authorizedRequest=original
assert(dispatch(nil,"tap",215,1280)=="full")
assert(reader.parts.full.loaded==1)
`, 'offline-fallback')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>2})
console.log('Passed offline fallback, reconnect, automatic images and retry')

// Actions cross the Lua / browser boundary. These tests never contact a service.
{
  let menu,html,link,browserUrl,title,notes=[]
  const app=boot({
    headline:text=>title=text,autoDownload:true,openBrowser:url=>{browserUrl=url;return true},
    measure:()=>30,text(){},rect(){},icon(){},page(){},linkAt:()=>link,
    notice:t=>notes.push(t),dialog:(_,labels)=>menu=labels.split('\n'),
    layout:body=>{ html=body; return 1 }
  },1000,1330)
  const tap=(x,y)=>app('tap',x,y)
  const choose=label=>{
    const i=menu.findIndex(s=>s.startsWith(label))
    assert(i>=0,'Missing '+label+' in '+menu)
    return app('choose',i+1)
  }
  app('paint')
  app('article')
  link='https://example.invalid/1:1'
  assert.equal(title,'The return of the night train')
  tap(245,22)
  choose('Open in browser')
  assert.equal(browserUrl,link)
  tap(650,1290)
  choose('Save to Instapaper')
  assert.equal(notes.at(-1),'Saved to Instapaper.')
  tap(650,1290)
  choose('Saved to Instapaper')
  link='https://rail.example/timetable'
  assert(html.includes('href="'+link+'"'))
  tap(540,350)
  assert.deepEqual(menu,['Read here','Save to Instapaper','Open in browser','Cancel'])
  choose('Read here')
  assert(html.includes('reaches the coast'))
  tap(70,1280)
  assert(title.includes('night train'))
  tap(540,350)
  choose('Save to Instapaper')
  assert(notes.includes('Saved to Instapaper.'))
  link=null
  tap(70,1280)
  const offline=()=>{tap(45,40);choose('Offline reading')}
  offline()
  assert(menu.includes('Automatic downloads · On'))
  assert(Number(menu.join(' ').match(/NewsBlur · (\d+) saved/)[1])>20)
  app('back')
  for(const name of ['NewsBlur','Instapaper']){
    offline()
    choose('Download '+name)
    assert(notes.at(-1).includes('saved for offline reading'))
    offline()
    choose(name+' ·')
    const first=menu[0]
    choose(first)
    assert.equal(title,first)
    tap(70,1280)
    choose('Back')
    app('back')
  }
  offline()
  choose('Clear downloads')
  choose('Remove')
  offline()
  assert(!menu.some(row=>row.includes(' saved')))
  console.log('Passed link reading, save, return and both offline libraries')
}

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui=m["ui/uimanager"]
local browser=ui:getTopmostVisibleWidget()
local story=browser.state.stories[1]
-- An unread tap arrives while the automatic read is in flight.
local client=browser.client
local calls={}
function client:markStoryAsRead()
    calls[#calls+1]="read"
    browser:setUnread(story,true)
    return true
end
function client:markStoryAsUnread() calls[#calls+1]="unread";return true end
local count=browser.state.feeds["1"].count
browser:setUnread(story,false)
assert(table.concat(calls,",")=="read,unread" and story._roomUnread and browser.state.feeds["1"].count==count)
local network=m['ui/network/manager']
function network:isConnected()return false end
function network:runWhenConnected()error("prompted") end
function network:turnOnWifiAndWaitForConnection(cb)self.attempted=true;cb()end
require('readingroom_ui').connected(function() network.ran=true end)
assert(network.attempted and network.ran)
local device=m.device
function device:isKindle()return true end
local lfs=m['libs/libkoreader-lfs']
lfs.attributes=function()return "directory" end
lfs.dir=function()local next="sleep.png";return function()local f=next;next=nil;return f end end
local defaults=require('readingroom_device')
G_reader_settings.screensaver_type="cover"
defaults.configure()
assert(G_reader_settings.screensaver_type=="cover")
G_reader_settings.screensaver_type="disable"
defaults.configure()
assert(G_reader_settings.screensaver_type=="random_image" and G_reader_settings.screensaver_show_message==false)
local images=require("readingroom_images")
local safe=images.prepare('<a href="javascript:evil()">x</a><a href="file:///etc">y</a><a href="https://example.org/news">z</a>')
assert(safe.links and not safe.html:find("javascript") and not safe.html:find("file:"))
local ok,item=require('readingroom_links').extract('<nav>menu</nav><main><script>bad</script><p>Read</p></main>','https://example.org')
assert(ok and item.story_content=='<p>Read</p>')
`, 'device-defaults')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>1})
console.log('Passed read/unread ordering, automatic Wi-Fi, stock artwork selection, URL filtering and text extraction')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui=m["ui/uimanager"]
local owner=ui:getTopmostVisibleWidget().owner
local plugin=owner.ui.instapaper
local offline=require("readingroom_offline")
local store=m.readingroom_store
local file=store.location("instapaper","sample")
local parsed,pages,total=0,0,105
function plugin:apiListBookmarks(folder,limit,offset)
    assert(folder=="unread" and limit==50)
    pages=pages+1
    local items={}
    for i=offset+1,math.min(total,offset+limit) do
        if i~=28 then items[#items+1]={bookmark_id=i,title="Saved "..i,url="https://example.invalid/"..i} end
    end
    return true,items,math.min(limit,total-offset),total
end
function plugin:apiGetArticleHtml(b)
    parsed=parsed+1
    return "<body>Text "..b.bookmark_id.."</body>"
end
local timers={}
function ui:scheduleIn(delay,fn)
    assert(not timers[delay])
    timers[delay]=fn
end
local function tick(delay)
    local fn=timers[delay]
    timers[delay]=nil
    fn()
end
owner:scheduleDownloads()
owner:onResume()
owner:onNetworkConnected()
assert(pages==0)
tick(2)
local saved=store.read(file).stories
assert(#saved==104 and parsed==104 and pages==3)
assert(store.body(file,saved[104])=="Text 105")
offline.auto(owner)
assert(pages==3)
store.read(file).updated=os.time()-1801
tick(1800)
tick(2)
assert(pages==6 and parsed==104)
G_reader_settings.readingroom_auto_download=false
offline.auto(owner,true)
assert(pages==6)
G_reader_settings.readingroom_auto_download=true
m["ui/network/manager"].isConnected=function()return false end
offline.auto(owner,true)
assert(pages==6)
m["ui/network/manager"].isConnected=function()return true end
total=2
offline.auto(owner,true)
assert(#store.read(file).stories==2 and not store.body(file,saved[104]))
local original=plugin.apiListBookmarks
function plugin:apiListBookmarks()return false end
offline.auto(owner,true)
assert(#store.read(file).stories==2)
plugin.apiListBookmarks=original
ui.scheduleIn=nil
local url
owner.ui.inksurf={}
m.inksurf_netsurf={available=function()return true end,run=function(_,link)url=link end}
dispatch(nil,"article")
local reader=ui:getTopmostVisibleWidget()
function reader.box:getLinkByPosition() return {uri=reader.link} end
dispatch(nil,"tap",540,350)
assert(ui:getTopmostVisibleWidget().buttons[1][1].text=="Open in InkSurf")
dispatch(nil,"choose",1)
assert(url and url==reader.link and ui:getTopmostVisibleWidget()==reader)
`, 'auto-downloads')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>1})
console.log('Passed automatic downloads, page offsets, cache reuse, pruning, opt-out and InkSurf return')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui=m['ui/uimanager']
dispatch(nil,"article")
local reader=ui:getTopmostVisibleWidget()
local box=reader.box
dispatch(nil,"swipe",750,300,"west")
dispatch(nil,"tap",315,1280)
local power=m.device:getPowerDevice()
local function tapHint(name)
    for _,c in ipairs(reader.controls) do
        if c.hint==name then
            dispatch(nil,"tap",c.x+c.w/2,c.y+c.h/2)
            return
        end
    end
    error("No button "..name)
end
tapHint("Increase Brightness")
assert(power:frontlightIntensity()==19)
tapHint("Decrease Brightness")
assert(power:frontlightIntensity()==18)
tapHint("Increase Warmth")
assert(power:frontlightWarmth()==4)
local light=reader.controls[3]
local warm=reader.controls[6]
dispatch(nil,"swipe",light.x+100,light.y+30,"west",light.x-50)
assert(power:frontlightIntensity()==0)
tapHint("Decrease Brightness")
assert(power:frontlightIntensity()==0)
tapHint("Increase Brightness")
assert(power:frontlightIntensity()==1)
dispatch(nil,"tap",warm.x+warm.w/2,warm.y+30)
assert(power:frontlightWarmth()==50)
reader:onGesture{ges="pan",pos={x=840,y=warm.y},start_pos={x=warm.x+100,y=warm.y+20}}
assert(power:frontlightWarmth()==50)
reader:onGesture{ges="pan_release",pos={x=830,y=warm.y}}
assert(power:frontlightWarmth()==100)
tapHint("Dark mode On")
assert(G_reader_settings.night_mode==true)
tapHint("Dark mode Off")
assert(G_reader_settings.night_mode==false)
assert(reader.options and reader.box==box and box.page_number==2)
dispatch(nil,"back")
local plugin=reader.browser.owner.ui.instapaper
local calls=0
function plugin:apiAddBookmark(params)
    calls=calls+1
    assert(params.url==reader.link)
    return calls==2
end
dispatch(nil,"tap",650,1290)
dispatch(nil,"choose",2)
assert(not reader.saved and calls==1)
dispatch(nil,"tap",650,1290)
dispatch(nil,"choose",2)
assert(reader.saved and calls==2)
dispatch(nil,"tap",650,1290)
dispatch(nil,"choose",2)
assert(calls==2 and ui:getTopmostVisibleWidget()==reader and reader.box==box and box.page_number==2)
m.device.hasNaturalLight=function() return false end
assert(#require("readingroom_device").lights()==1)
m.device.hasFrontlight=function() return false end
assert(#require("readingroom_device").lights()==0)
`, 'reader-controls')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice(){},layout:()=>3})
console.log('Passed light controls, dark mode, page retention, action menu save and retry')

// Rich article content uses the same renderer for feeds, full text, saved
// articles and linked pages. All video IDs and URLs below are fixtures.
fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local images=require("readingroom_images")
local tables=require("readingroom_tables")
local links=require("readingroom_links")
local ui=m["ui/uimanager"]
local embed='<IFRAME title="Test" data-src="//www.youtube-nocookie.com/embed/TrainDemo01?start=15" allowfullscreen></IFRAME>'
local watch="https://www.youtube.com/watch?v=TrainDemo01"
local part=images.prepare(embed)
assert(part.count==1 and part.links and not part.html:find("iframe"))
assert(part.slots[1][1]=="https://i.ytimg.com/vi/TrainDemo01/hqdefault.jpg")
local offline=images.render(part,{})
assert(offline:find(watch,1,true) and offline:find("15s") and offline:find("YouTube · Test",1,true))
assert(not offline:find("<img"))
assert(images.render(part,{[part.slots[1][1]]="poster.jpg"}):find('src="poster.jpg"',1,true))
assert(images.prepare('<lite-youtube videoid="TrainDemo01"></lite-youtube>').count==1)
assert(images.prepare('<embed src="https://www.youtube.com/v/TrainDemo01">').count==1)
assert(images.prepare("","https://youtu.be/TrainDemo01").count==1)
assert(images.prepare('<iframe src="https://youtube.com.bad.example/embed/TrainDemo01"></iframe>').count==0)
assert(not images.youtube("https://www.youtube.com/embed/short"))
assert(not images.youtube("javascript:alert(1)"))
assert(not images.instapaperBody(nil,"https://example.org/article"))
assert(images.instapaperBody("<HTML><BODY class='article'>Hello</BODY></HTML>")=="Hello")
assert(images.instapaperBody("<body> </body>",watch):find(watch,1,true))
local full=images.withFeedVideos("<p>Text</p>",embed..embed)
assert(images.prepare(full).count==1 and images.withFeedVideos(full,embed)==full)
local ok,linked=links.extract("<article>"..embed.."</article>","https://news.example/test")
assert(ok and images.prepare(linked.story_content).count==1)

local src='<table style="width:3000px"><caption>Fares</caption><thead><tr><th>Station</th><th>Fare</th><th>Time</th></tr></thead>'
local markup=images.prepare(src..'<tr><td>Exeter</td><td>£10</td><td>13:20</td></tr></table>').html
local small=tables.render(markup,30)
assert(small:find("Fares")<small:find("<table>") and small:find("<th>Station</th>") and not small:find("3000px"))
assert(tables.render(markup,9):find("<b>Fare</b>  £10"))
local merged=images.prepare(src..'<tr><td rowspan=2>Exeter</td><td>£10</td><td>13:20</td></tr><tr><td colspan="2">Cancelled</td></tr></table>').html
assert(tables.render(merged,30):find("<b>Fare / Time</b>  Cancelled",1,true))
local outer=images.prepare('<table role="presentation"><tr><td>First'..markup..'Last</td></tr></table>').html
local flattened=tables.render(outer,30)
assert(flattened:find("First")<flattened:find("<table>") and flattened:find("</table>")<flattened:find("Last"))
assert(not flattened:find("presentation"))
dispatch(nil,"article")
local reader=ui:getTopmostVisibleWidget()
m.device.isKindle=function()return true end
local code
m["ui/widget/qrmessage"]={new=function(_,params)code=params.text;return {} end}
links.menu(reader,watch)
local menu=ui:getTopmostVisibleWidget()
assert(menu.buttons[1][1].text:find("QR code",1,true))
menu.buttons[1][1].callback()
assert(code==watch)
`, 'rich-articles')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>1})
console.log('Passed HTML tables, merged cells, video posters, full-text fallback and QR handoff')

// Exercise the article allowlist separately from the browser's tolerant HTML
// parser. The Paperwhite also needs explicit numbering and line breaks.
fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local images=require("readingroom_images")
local function clean(s)
    return images.render(images.prepare(s),{})
end
local html=clean([=[<!doctype html><HEAD><title>Ignore</title></HEAD>
    <p>2 < 3 and 7 > 4</p><p>Numbers < 10</p>
    <STYLE>body{display:none}</STYLE><Script>ignore()</Script>
    <div hidden><div>Secret</div>banner</div><p style="display: none">Ad</p>
    <div title="hidden">Visible</div><pre>value onload="literal"</pre>
    <p>東京 · café</p>]=])
assert(html:find("2 &lt; 3 and 7 > 4",1,true) and html:find("Numbers &lt; 10",1,true))
assert(html:find("Visible") and html:find("東京 · café",1,true))
assert(not html:find("Ignore") and not html:find("ignore") and not html:find("banner") and not html:find("Secret"))
assert(not html:find("Ad") and not html:find("display") and html:find('onload&#61;"literal"',1,true))
local long="https://news.example/"..string.rep("abc",40)
local wrapped=clean('<a title="A > B" href="'..long..'">'..long..'</a><pre><code>'..long..'</code></pre>')
assert(wrapped:find('href="'..long..'"',1,true) and not wrapped:find('B">',1,true))
assert(wrapped:find("&#8203;",1,true))
assert(wrapped:gsub("&#8203;","")=='<a href="'..long..'">'..long..'</a><pre><code>'..long..'</code></pre>')
local numbered=clean('<ol start="5"><li>Five<ul><li>Nested</li></ul></li><li value="9">Nine</li><li>Ten</li></ol>')
assert(numbered:find("5. Five",1,true) and numbered:find("<li>Nested</li>",1,true))
assert(numbered:find("9. Nine",1,true) and numbered:find("10. Ten",1,true))
local picture=images.prepare([=[<picture>
    <source srcset="https://cdn.example/s.jpg 480w, https://cdn.example/l.jpg 1280w">
    <img src="https://cdn.example/fallback.jpg" alt="Lake <dusk>">
    </picture><img style="display:none" src="https://cdn.example/pixel">]=])
assert(picture.count==1 and picture.slots[1][1]=="https://cdn.example/l.jpg")
assert(picture.slots[1][2]=="https://cdn.example/fallback.jpg")
assert(images.render(picture,{}):find("Lake &lt;dusk",1,true))
assert(images.render(picture,{["https://cdn.example/fallback.jpg"]="fallback.jpg"}):match('^%s*<img src="fallback.jpg">%s*$'))
local ok=require("readingroom_links").extract('<article><img src="https://example.org/one.jpg"></article>','https://example.org')
assert(ok)
local video='<video poster="https://news.example/still.jpg" title="At dawn"><source src="https://news.example/film.mp4"><source src="https://news.example/second.webm"></video>'
local audio='<audio src="https://news.example/podcast.mp3"></audio>'
local media=images.prepare(video..audio)
assert(media.count==1 and media.slots[1][1]=="https://news.example/still.jpg")
assert(media.media["https://news.example/film.mp4"] and media.media["https://news.example/podcast.mp3"])
assert(not media.html:find("second.webm") and media.html:find("Video · At dawn",1,true))
assert(images.hasContent(audio,nil,true) and images.hasContent(video,nil,true))
assert(not images.hasContent('<img src="https://news.example/image.jpg">',nil,true))
assert(images.hasContent('<img src="https://news.example/image.jpg" alt="Lake">',nil,true))
assert(not images.hasContent('<audio src="file:///local"></audio>',nil,false))
local compact=clean('<table><tr><th>Place<th>Time<tr><td>North<td>09:10</table>')
assert(require("readingroom_tables").render(compact,30)=='<table><tr><th>Place</th><th>Time</th></tr><tr><td>North</td><td>09:10</td></tr></table>')
local footnote=clean('<a href="#fn:1">Note</a><p id="fn:1">Text</p>')
assert(footnote=='<a href="#rr-fn:1">Note</a><p id="rr-fn:1">Text</p>')
dispatch(nil,"article")
local reader=m["ui/uimanager"]:getTopmostVisibleWidget()
function reader.box:getLinkByPosition()return {page=2}end
dispatch(nil,"tap",600,300)
assert(reader.box.page_number==3)
function reader.box:getLinkByPosition()return {page=0}end
dispatch(nil,"tap",600,300)
assert(reader.box.page_number==1)
`, 'html-regressions')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>3})
console.log('Passed comparison signs, hidden content, wrap points, image fallbacks, numbering, optional tags and footnotes')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"instapaper")
local m=package.loaded
local ui,net,store=m["ui/uimanager"],m["ui/network/manager"],m.readingroom_store
local function top()return ui:getTopmostVisibleWidget()end
local browser=top()
local owner,plugin=browser.owner,browser.plugin
local offline=require("readingroom_offline")
local file=store.location("instapaper","sample")
local originalList=plugin.apiListBookmarks
function plugin:apiListBookmarks(...)
    local ok,items,count,total=originalList(self,...)
    for _,item in ipairs(items) do
        if item.bookmark_id==3 then item.url="https://youtu.be/TrainDemo01" end
    end
    return ok,items,count,total
end
local parses,parse={},plugin.apiGetArticleHtml
function plugin:apiGetArticleHtml(b)
    local id=tostring(b.bookmark_id)
    parses[id]=(parses[id] or 0)+1
    if id=="3" then return nil,"No readable text" end
    return parse(self,b)
end
-- Saving offline reuses an already open article, and the viewer can do the reverse.
browser:article(2)
top():close()
offline.auto(owner)
assert(parses["2"]==1 and store.body(file,{id="2"}))
assert(store.body(file,{id="3"}):find("https://www.youtube.com/watch?v=TrainDemo01",1,true))
browser.state.stories[1]._roomPosition=.8
browser:article(1)
assert(parses["1"]==1 and top().box.page_number==5,"lost progress after loading an image")
assert(top().parts.feed.html:find("Border Junction") and top().parts.feed.html:find("https://rail.example/timetable",1,true))
dispatch(nil,"tap",925,1290)
assert(top()==browser and not browser.state.seen["1"])
assert(store.read(file).stories[1].id~="1" and not store.body(file,{id="1"}))
browser:select("starred")
browser:select("unread")
local flush
function browser:request(work,done) flush=function()done(work(plugin))end end
browser:manage(browser.state.stories[1],"archive")
browser:select("starred")
flush()
assert(browser.state.id=="starred" and browser.state.seen["2"])
assert(not browser.cache.lists.unread.seen["2"] and not store.body(file,{id="2"}))

-- Simulate restarting offline, with a newer pending position than the snapshot.
local list=plugin.apiListBookmarks
function plugin:apiListBookmarks()error("offline list request")end
function plugin:getPendingProgress()return {["3"]={progress=.6,progress_timestamp=10}}end
net.isConnected=function()return false end
plugin._readingRoom=nil
local cold=owner:openSection("instapaper","unread",browser)
assert(cold.state.downloaded and cold.state.stories[1]._roomPosition==.6)
assert(cold.state.stories[2]._roomPosition==.68 and cold.state.stories[2].bookmark.word_count>0)
cold:article(1)
assert(top().box.page_number==4 and parses["3"]==1)
assert(top().parts.feed.html:find("YouTube") and top().parts.feed.links)
top():turn(-1)
top():close()
assert(plugin.progress["3"]==.4 and owner:available(owner.recent[1]))
net.isConnected=function()return true end
plugin.apiListBookmarks=list
cold:onNetworkConnected()
assert(not cold.state.downloaded and cold.state.stories[1].bookmark.bookmark_id==3)
plugin._readingRoom=nil
function plugin:apiListBookmarks()return false end
local failed=owner:openSection("instapaper","unread",cold)
assert(failed.state.downloaded and failed.state.seen["3"])
plugin.oauth_token="another-account"
assert(not offline.instapaperBody(owner,3) and not offline.instapaperItems(owner))
`, 'instapaper-offline')({
  measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,
  layout:html=>html.includes('departure board')&&!html.includes('src="rail.svg"')?1:5,
})

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
start(nil,host,1000,1330,"news")
local news=package.loaded["ui/uimanager"]:getTopmostVisibleWidget()
local plugin=news.owner.ui.instapaper
local offsets={}
function plugin:apiListBookmarks(folder,limit,offset)
    table.insert(offsets,offset)
    if offset==0 then return true,{},50,65 end
    local items={}
    for id=offset+1,offset==50 and 55 or 65 do
        table.insert(items,{bookmark_id=id,url="https://example.org/"..id})
    end
    return true,items,#items,65
end
local view=news.owner:openSection("instapaper","unread",news)
local s=view.state
assert(#s.stories==5 and s.stories[1].story_title=="https://example.org/51")
view:page(false,1)
assert(#s.stories==15 and s.rightPage==1 and not s.more)
assert(table.concat(offsets,",")=="0,50,55")
view:page(false,1)
assert(s.rightPage==2 and s.stories[view.pageSize+1].bookmark.bookmark_id==51+view.pageSize)
`, 'instapaper-deleted-pages')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail})
console.log('Passed Instapaper download reuse, image pagination, archive races, offline resume and deleted pages')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui,net=m["ui/uimanager"],m["ui/network/manager"]
local function top()return ui:getTopmostVisibleWidget()end
local news=top()
local owner=news.owner
local offline=require("readingroom_offline")
offline.auto(owner)
news.client._roomState=nil
net.isConnected=function()return false end
local cached=owner:openSection("newsblur",nil,news)
assert(cached.state.downloads and #cached.state.stories>20 and #cached.rows>2)
cached:loadFeed("1","unread")
assert(cached.state.stories[1].story_feed_id=="1")
net.isConnected=function()return true end
cached:onNetworkConnected()
assert(not cached.state.downloads and cached.state.id=="1" and #cached.state.stories==10)
local cache=require("readingroom_cache")
local files={}
cache.lookup({sha=function()return "abc"end,dir="/mock",relative="folder"},{slots={{"photo"}}},files)
assert(files.photo=="folder/abc")
`, 'cached publishers and image reuse')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5,...{}})
console.log('Passed cached publishers and image reuse')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui,net=m["ui/uimanager"],m["ui/network/manager"]
local function top()return ui:getTopmostVisibleWidget()end
local news=top()
local owner=news.owner
local offline=require("readingroom_offline")
offline.auto(owner)
local queue=require("readingroom_queue")
net.isConnected=function()return false end
local view=owner:openSection("newsblur",nil,news)
local first=view.state.stories[1]
view:article(1)
assert(top().box and not first._roomUnread)
top():barTap("unread")
assert(#queue.pending(owner,"newsblur")==1 and queue.pending(owner,"newsblur")[1].unread)
top():barTap("unread")
top():barTap("save")
assert(top().saved)
top():close()
local saved=owner:openSection("instapaper","unread",view)
local plugin=saved.plugin
local target=saved.state.stories[1]
saved:star(target)
saved:manage(target,"archive")
assert(not saved.state.seen["1"] and #queue.pending(owner,"instapaper")==3)
owner.outboxes=nil
plugin._readingRoom=nil
saved=owner:openSection("instapaper","unread",saved)
assert(not saved.state.seen["1"] and #queue.pending(owner,"newsblur")==1)
local calls={}
function plugin:apiAddBookmark()return false end
net.isConnected=function()return true end
queue.drain(owner,"instapaper")
assert(#queue.pending(owner,"instapaper")==3)
plugin.oauth_token="different"
assert(#queue.pending(owner,"instapaper")==0)
plugin.oauth_token="sample"
function plugin:apiAddBookmark(data) table.insert(calls,"save");return true end
function plugin:apiBookmarkAction(action,id)table.insert(calls,action);return true end
queue.drain(owner,"instapaper")
queue.drain(owner,"newsblur")
assert(table.concat(calls,",")=="save,star,archive")
assert(#queue.pending(owner,"instapaper")==0 and #queue.pending(owner,"newsblur")==0)
assert(not offline.instapaperBody(owner,"1") and news.client.read[first.story_hash])
`, 'offline edits, restart, failed sync, account isolation and retry')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5,...{notice:msg=>assert.equal(msg,"Queued for Instapaper.")}})
console.log('Passed offline edits, restart, failed sync, account isolation and retry')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui,net=m["ui/uimanager"],m["ui/network/manager"]
local function top()return ui:getTopmostVisibleWidget()end
local news=top()
local owner=news.owner
local offline=require("readingroom_offline")
news:article(1)
local reader=top()
local original=reader.box
dispatch(nil,"tap",500,550)
assert(reader.immersive and reader.box==original)
dispatch(nil,"tap",500,550)
assert(not reader.immersive and reader.box==original)
reader:turn(2)
dispatch(nil,"tap",315,1290)
for _,control in ipairs(reader.controls) do
    if control.hint=="Page layout" then control.fn() end
end
dispatch(nil,"paint")
assert(reader.layoutPanel)
local margin=reader.margin
reader.controls[11].fn()
assert(reader.margin>margin and reader.box.page_number==3)
reader:toggleOptions()
local tools=require("readingroom_reader_tools")
assert(tools.handle(reader,"https://readingroom.invalid/photo/1"))
local part={}
local note=tools.decorate(part,'<a href="#rr-fn:1">1</a><p id="rr-fn:1">A small note.</p>')
assert(note:find("note/rr-fn:1",1,true) and part.notes["rr-fn:1"]=="A small note.")
reader:close()
news.state.stories[1]._roomPosition=nil
news:article(1)
assert(top().box.page_number==3)
dispatch(nil,"tap",500,1290)
assert(top().buttons and #top().buttons>=3)
`, 'immersive reading, layout, zoom, notes and resume')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5,...{zoom:path=>assert(path.endsWith('rail.svg'))}})
console.log('Passed immersive reading, layout, zoom, notes and resume')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui,net=m["ui/uimanager"],m["ui/network/manager"]
local function top()return ui:getTopmostVisibleWidget()end
local news=top()
local owner=news.owner
local offline=require("readingroom_offline")
local folder=news.state.roots[1]
local publisher=news.state.feeds["1"]
news:sourceMenu(folder)
dispatch(nil,"choose",1)
assert(news.state.id==folder.id and #news.state.stories==10)
local seen={}
for _,story in ipairs(news.state.stories) do
    assert(folder.publishers[story.story_feed_id])
    seen[story.story_feed_id]=true
end
assert(seen["1"] and seen["2"])
news:sourceMenu(publisher)
dispatch(nil,"choose",1)
assert(news.rows[2].pin and news.rows[2].node==publisher)
news:sourceMenu(publisher)
dispatch(nil,"choose",3)
news:sourceMenu(publisher)
dispatch(nil,"choose",4)
news:select(publisher)
offline.auto(owner,true)
local story=news.state.stories[1]
assert(offline.linked(owner,story.story_hash,story.permalink))
net.isConnected=function()return false end
m["socket.http"].request=function()error("Offline link should use local text")end
local view=owner:openSection("newsblur",nil,news)
local group=view.state.feeds[folder.id]
assert(group and group.publishers["1"])
view:loadFeed(group.id,"unread")
view:article(1)
local reader=top()
assert(reader.linkBlog)
require("readingroom_links").menu(reader,reader.link)
assert(top().browser.parent==reader and top().story.story_title=="Night trains")
top():close()
assert(top()==reader)
local mock={}
function mock:authorizedRequest(req)
    assert(req.body:find("feeds=12",1,true) and req.body:find("order=oldest",1,true))
    return true,{stories={}}
end
function mock:fetchStories()return self:authorizedRequest({url="/reader/river_stories",body="order=newest"})end
assert(require("readingroom_images").fetchStories(mock,"",{publishers={["12"]=true},oldest=true}))
`, 'folder streams, pinning, publisher settings and downloaded linked articles')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5,...{}})
console.log('Passed folder streams, pinning, publisher settings and downloaded linked articles')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui,net=m["ui/uimanager"],m["ui/network/manager"]
local function top()return ui:getTopmostVisibleWidget()end
local news=top()
local owner=news.owner
local offline=require("readingroom_offline")
offline.auto(owner,true)
local saved=owner:openSection("instapaper","unread",news)
function saved.plugin:apiGetArticleHtml()error("No extra parse for a download") end
net.isConnected=function()return false end
saved:library("resume")
assert(#saved.state.stories==2)
saved:library("progress")
assert(saved.state.stories[1]._roomPosition==.68)
saved:library("short")
assert(#saved.state.stories==5 and saved.state.stories[5].bookmark.word_count<=1100)
saved:library("sort")
dispatch(nil,"choose",4)
assert(saved.state.view=="longest" and saved.state.stories[1].bookmark.word_count>2000)
saved:library("search","PILLOW")
assert(saved.state.total==1 and saved.state.stories[1].bookmark.bookmark_id=="1")
saved:article(1)
assert(top().box)
top():turn(1)
top():close()
saved:library("resume")
assert(saved.state.total==3 and saved.state.stories[1]._roomPosition==.2)
saved:library("search","[missing]")
assert(saved.state.total==0)
saved:library("shuffle")
assert(top().box)
top():close()
saved:select("unread")
assert(saved.state.id=="unread" and saved.state.total>5)
`, 'Instapaper library, sort, progress, short reads, full-text search and shuffle')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5,...{}})
console.log('Passed Instapaper library, sort, progress, short reads, full-text search and shuffle')

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui,net=m["ui/uimanager"],m["ui/network/manager"]
local news=ui:getTopmostVisibleWidget()
local owner=news.owner
local offline=require("readingroom_offline")
local view=require("readingroom_ui")
local now=1700000000
assert(view.age(now-120,now)=="2m ago" and view.age((now-3600)*1000.0,now)=="1h ago")
assert(view.age(0,now)=="" and view.age(nil,now)=="")
local icon=require("readingroom_sites")
assert(not icon.image("<html>404</html>"))
local png=string.char(137).."PNG"..string.char(13,10,26,10,0,0,0,13).."IHDR"..string.char(0,0,0,16,0,0,0,16)..string.rep("X",10)
local ico=string.char(0,0,1,0,1,0,16,16,0,0,1,0,32,0,#png,0,0,0,22,0,0,0)..png
assert(icon.image(ico)==png and not icon.image(ico:sub(1,-2)))
dispatch(nil,"paint")
local buttons=0
for _,hit in ipairs(news.hits) do
    if hit.hint=="Display settings" then buttons=buttons+1 end
    assert(hit.hint~="Toggle dark mode")
end
assert(buttons==1)
dispatch(nil,"tap",850,39)
assert(news.options and #news.controls==8)
dispatch(nil,"tap",news.controls[8].x+10,news.controls[8].y+30)
assert(G_reader_settings.night_mode and news.options)
dispatch(nil,"back")
dispatch(nil,"tap",850,39)
assert(news.options and G_reader_settings.night_mode)
dispatch(nil,"tap",news.controls[2].x+10,news.controls[2].y+30)
assert(m.device:getPowerDevice():frontlightIntensity()==19)
dispatch(nil,"back")
local plugin=owner.ui.instapaper
local original=plugin.apiListBookmarks
function plugin:apiListBookmarks(...)
    local ok,items,n,total=original(self,...)
    for _,b in ipairs(items) do b.word_count=nil end
    return ok,items,n,total
end
offline.auto(owner,true)
local snapshot=offline.snapshot(owner,"newsblur")
local total=#snapshot.stories+#offline.snapshot(owner,"instapaper").stories
assert(offline.status(owner)==total.." saved")
snapshot.tree=nil
for _,item in ipairs(snapshot.stories) do item.source="bad.example" end
news.client._roomState=nil
owner.offlineStats=nil
net.isConnected=function()return false end
local cold=owner:openSection("newsblur",nil,news)
offline.auto(owner)
assert(offline.status(owner)=="Offline · "..total)
assert(cold.state.feeds["1"].title=="The City Desk")
net.isConnected=function()return true end
function plugin:apiGetArticleHtml()error("Extra parse")end
local saved=owner:openSection("instapaper","unread",cold)
assert(view.minutes(saved.state.stories[1])~="" and not saved.state.downloaded)
-- Without a supplied count or saved body, measure visible stories without opening them.
local first=saved.state.stories[1]
local id=tostring(first.bookmark.bookmark_id)
saved.cache.words[id]=nil
first.bookmark.word_count=nil
m.readingroom_store.discard("instapapersample",id)
local parsed=0
function plugin:apiGetArticleHtml(b)
    parsed=parsed+1
    return "<body>"..string.rep("word ",221).."</body>"
end
local tick
function ui:scheduleIn(_,fn)tick=fn end
saved:measurePage()
tick()
assert(parsed==1 and view.minutes(first)=="2 min" and ui:getTopmostVisibleWidget()==saved)
owner.downloads={newsblur={phase="Saving",count=5}}
assert(offline.status(owner)=="Saving · 5")
`, 'List metadata, home lighting and restart')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5})
console.log('Passed list metadata, home lighting and restart')

// Capture only stage, outcome, HTTP status and timing, even if the server
// includes an account-specific response body in the plugin's error.
{
  const notices=[], logs=[]
  fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local ui=m["ui/uimanager"]
local news=ui:getTopmostVisibleWidget()
local client=news.client
local tree,stories=client.buildTree,client.fetchStories
m.logger.info=function(...)host:log(table.concat({...}," "))end
local old=news.state
local calls=0
function client:buildTree()
    calls=calls+1
    return false,"NewsBlur request failed (HTTP 429 - PRIVATE_RESPONSE)"
end
news:refresh()
assert(news.state==old and calls==1 and not news.updating)
calls=0
function client:buildTree(...)
    calls=calls+1
    if calls==1 then return false,"HTTP wantread" end
    return tree(self,...)
end
news:refresh()
assert(news.state~=old and calls==2)
old=news.state
client.buildTree=tree
function client:fetchStories()return false,"HTTP 503 - PRIVATE_RESPONSE" end
news:refresh()
assert(news.state==old)
client.fetchStories=stories
client.cookie,client.last_login="stale",os.time()
function client:buildTree(...)
    if self.cookie then return false,"HTTP 401 - PRIVATE_RESPONSE" end
    self.cookie="fresh"
    return tree(self,...)
end
news:refresh()
assert(client.cookie=="fresh" and news.state~=old)
client.buildTree=tree
local images=require("readingroom_images")
local mock={fetchStories=function(self)return self:authorizedRequest({})end}
for _,response in ipairs({{authenticated=false,stories={}},{code=-1},{}}) do
    function mock:authorizedRequest()return true,response end
    assert(not images.fetchStories(mock,"1",{}))
end
function mock:authorizedRequest()return true,{stories={}} end
assert(images.fetchStories(mock,"1",{}))
-- Model isolated worker memory. Only the result is shared with the parent.
m.readingroom_news_request=nil
local workers={}
local proxy={}
m.readingroom_job=function(work,finish)
    table.insert(workers,function()
        local cookie,login=proxy.cookie,proxy.last_login
        local ok,result=work()
        proxy.cookie,proxy.last_login=cookie,login
        finish(ok,result)
    end)
end
local request=require("readingroom_news_request")
local logins,results=0,0
local function work()
    if not proxy.cookie then
        proxy.cookie,proxy.last_login="PRIVATE_RESPONSE",os.time()
        logins=logins+1
    end
    return true,{}
end
local function done(ok)assert(ok);results=results+1 end
request.read(proxy,"refresh",work,done)
request.read(proxy,"downloads",work,done)
assert(#workers==1)
table.remove(workers,1)()
table.remove(workers,1)()
assert(logins==1 and results==2 and not proxy._roomLogin)
`, 'NewsBlur refresh and session reuse')({measure:()=>30,text(){},rect(){},icon(){},page(){},layout:()=>3,
    notice:t=>notices.push(t),log:t=>logs.push(t)})
  assert.equal(notices.length,2)
  assert.match(notices[0],/limiting requests/)
  assert.match(notices[1],/temporarily unavailable/)
  assert(logs.some(s=>s.includes('publishers limited 429')))
  assert(logs.some(s=>s.includes('headlines server 503')&&s.includes('retry')))
  assert(![...logs,...notices].some(s=>/PRIVATE_RESPONSE|Wi-Fi|Offline/.test(s)))
  console.log('Passed NewsBlur refresh, session reuse, retry, error privacy and cached list retention')
}

fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local ui=package.loaded["ui/uimanager"]
local scheduled,dirty
function ui:scheduleIn(delay,fn)assert(delay>0 and delay<=60);scheduled=fn end
function ui:unschedule(fn)assert(fn==scheduled);scheduled=nil end
function ui:setDirty(_,_,region)dirty=region end
dispatch(nil,"article")
local reader=ui:getTopmostVisibleWidget()
local box=reader.box
dispatch(nil,"tap",500,600)
scheduled()
assert(reader.immersive and dirty.w<100 and dirty.h<=44 and reader.box==box)
dispatch(nil,"back")
assert(not scheduled)
`, 'Clock redraw and cleanup')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5})
console.log('Passed clock refresh area, page retention and timer cleanup')

// A plan notice describes the combined list. Individual publishers have
// separate endpoints and their unread downloads can still be used offline.
fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
local dispatch=start(nil,host,1000,1330,"news")
local m=package.loaded
local news=m["ui/uimanager"]:getTopmostVisibleWidget()
local owner,client=news.owner,news.client
local offline=require("readingroom_offline")
local original=client.fetchStories
local river="__newsblur_all_unread__"
local calls={}
local restricted=false
local checking=false
local warmed=0
local cache=require("readingroom_cache")
cache.forService=function(_,service)if service=="newsblur" then return {dir=".",sha=function()return "sample"end} end end
cache.warm=function()
    assert(calls["2"] and #(news.state.incoming or news.state).stories==30)
    warmed=warmed+1
end
cache.trim=function()end
client.read={}
function client:buildTree()
    local nodes={}
    for i=1,4 do
        nodes[i]={kind="feed",id=tostring(i),feed={nt=i==3 and 0 or 15,active=i~=4},title="Paper "..i}
    end
    nodes[5]=nodes[1]
    return true,{children=nodes}
end
function client:authorizedRequest()
    return true,{code=0,message="Premium plan notice",stories={{story_hash="1:1",story_title="Live",
        story_content="<p>Text</p>",story_feed_id="1",timestamp=os.time()}}}
end
function client:fetchStories(id,opts)
    calls[id]=(calls[id] or 0)+1
    if id==river then
        assert(opts.page==1)
        local ok,data=self:authorizedRequest({url="/reader/river_stories",body="order=newest"})
        if data.message then return false,"Premium required" end
        return ok,data
    end
    if checking and id=="2" and opts.page==1 then
        dispatch(nil,"draw")
        assert(#news.state.stories==1 and not news.state.incoming and warmed==0)
        assert(offline.status(owner):find("Feeds"))
    end
    if restricted and id=="1" then return false,restricted end
    return original(self,id,opts)
end
news:refresh()
news:loadFeed(river,"unread")
assert(news.state.limited and not news.state.more and news.state.stories[1].story_title=="Live")
news:refresh()
assert(news.state.id==river and news.state.limited)
assert(news.state.feeds[river].count==30 and news.state.feeds["4"].count==0)
checking=true
calls={}
offline.auto(owner,true)
local saved=offline.snapshot(owner,"newsblur")
assert(#saved.stories==30 and saved.updated and #news.state.stories==1 and warmed==30)
assert(news.state.incoming.new and #news.state.incoming.stories==30)
dispatch(nil,"draw")
dispatch(nil,"tap",730,111)
assert(#news.state.stories==30 and not news.state.incoming)
for i=2,30 do
    local a,b=news.state.stories[i-1],news.state.stories[i]
    assert(a.timestamp>b.timestamp or (a.timestamp==b.timestamp and a.story_hash<b.story_hash))
end
checking=false
news:page(false,1)
local anchor=news.state.stories[11]
anchor.read,anchor._roomUnread=true,false
offline.auto(owner,true)
assert(news.state.rightPage==2 and news.state.stories[11]==anchor and anchor.read)
local overlay={}
local ui=m["ui/uimanager"]
ui:show(overlay)
local revision=news.state.revision
offline.auto(owner,true)
assert(news.state.revision~=revision and news.state.stories[11]==anchor)
ui:close(overlay)
dispatch(nil,"draw")
assert(news.state.revision==client._roomRevision and news.state.stories[11]==anchor)
assert(calls[river]==3 and calls["1"]==6 and calls["2"]==6 and not calls["3"] and not calls["4"])
assert(not owner.offlineErrors.newsblur and not news.state.incoming)
-- An unchanged feed is reusable. A changed ID with the same count is not.
local groups={["1"]={},["2"]={}}
for _,item in ipairs(saved.stories) do table.insert(groups[item.feed],item.id) end
local request=client.authorizedRequest
client.BASE_URL="https://example.invalid"
function client:authorizedRequest(opts)
    if opts.url:find("unread_story_hashes") then
        assert(opts.method=="GET")
        return true,{unread_feed_story_hashes=groups}
    end
    return request(self,opts)
end
cache.warm=function()end
calls={}
offline.auto(owner,true)
assert(calls[river]==1 and not calls["1"] and not calls["2"] and not news.state.incoming)
groups["2"][1]="2:changed"
calls={}
offline.auto(owner,true)
assert(not calls["1"] and calls["2"]==2)
client.BASE_URL=nil
-- A change on a later page stays pending through a reader overlay and refresh.
local prev=client.fetchStories
function client:fetchStories(id,opts)
    local ok,data=prev(self,id,opts)
    if ok and id=="1" and opts.page==1 then
        data.stories[1]={story_hash="1:new",story_feed_id="1",story_title="New",
            timestamp=os.time()+500,story_content="<p>News</p>"}
    end
    return ok,data
end
ui:show(overlay)
offline.auto(owner,true)
ui:close(overlay)
dispatch(nil,"draw")
assert(news.state.incoming.new and news.state.stories[11]==anchor and news.state.rightPage==2)
local prior=news.state.stories
assert(m.readingroom_store.body(news.state.file,prior[1].download))
news:refresh()
assert(news.state.stories==prior and news.state.rightPage==2 and news.state.incoming)
dispatch(nil,"draw")
dispatch(nil,"tap",730,111)
assert(news.state.stories[1].story_hash=="1:new" and news.state.rightPage==1 and not news.state.incoming)
client.fetchStories=prev
-- Back online with an interrupted cache in publisher order. Keep the
-- visible page and old text until the reader chooses the new edition.
local index=offline.snapshot(owner,"newsblur")
index.stories[1],index.stories[30]=index.stories[30],index.stories[1]
index.updated=nil
client._roomState=nil
local net=m["ui/network/manager"]
net.isConnected=function()return false end
news=owner:openSection("newsblur",nil,news)
assert(news.state.downloads and news.state.stories[1].story_hash=="1:new")
news:page(false,1)
prior=news.state.stories
net.isConnected=function()return true end
news:onNetworkConnected()
assert(news.state.limited and news.state.stories==prior and news.state.rightPage==2)
offline.auto(owner,true)
assert(news.state.incoming.new and news.state.stories==prior and news.state.rightPage==2)
news:onNetworkDisconnected()
assert(news.state.downloads and news.state.stories==prior and news.state.rightPage==2)
dispatch(nil,"draw")
dispatch(nil,"tap",730,111)
assert(news.state.rightPage==1 and not news.state.incoming and news.state.stories~=prior)
news:onNetworkConnected()
news:loadFeed("2","unread")
assert(#news.state.stories==10 and news.state.more and not news.state.limited)
news:refresh()
assert(news.state.id=="2" and #news.state.stories==10)
cache.warm=function()end
for _,err in ipairs({"HTTP 404","Premium required"}) do
    restricted=err
    calls={}
    offline.auto(owner,true)
    assert(calls["1"]==1 and calls["2"]==2)
    assert(#offline.snapshot(owner,"newsblur").stories==30 and owner.offlineErrors.newsblur)
end
`, 'Limited combined feed and normal publisher sync')({measure:()=>30,text(){},rect(){},icon(){},page(){},notice:assert.fail,layout:()=>5})
console.log('Passed limited combined feed, publisher refresh, pagination and offline retention')

// Emulate RSS Reader's split URL and form, including its loss of false flags.
fengari.load('local function start(...)\n'+source()+'\nend\n'+String.raw`
local _,host=...
start(nil,host,1000,1330,"news")
local images=require("readingroom_images")
local mock={}
function mock:fetchStories(id)
    local river=id=="__newsblur_all_unread__"
    local ok,data=self:authorizedRequest{method="POST",body="read_filter=unread&order=newest&include_story_content=1",
        url=(river and "/reader/river_stories" or "/reader/feed/7").."?page=2"}
    return ok,{stories=data.stories,more_stories=data.has_more or nil}
end
function mock:authorizedRequest(req)
    if req.url:find("river_stories") then
        assert(req.method=="POST" and req.body:find("page=2") and req.body:find("feeds=7"))
    else
        assert(req.method=="GET" and not req.body)
        for _,param in ipairs({"page=2","order=oldest","read_filter=unread","include_story_content=1","dashboard=1"}) do
            assert(req.url:find(param,1,true))
        end
    end
    return true,{stories={{story_hash="7:abc"}},has_more=false}
end
local ok,page=images.fetchStories(mock,"7",{oldest=true,background=true})
assert(ok and page.more_stories==false)
assert(images.fetchStories(mock,"__newsblur_all_unread__",{publishers={["7"]=true}}))
`, 'NewsBlur request parameters')({notice:assert.fail})
console.log('Passed publisher query, River form and last-page handling')
