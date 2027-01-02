const find = selector => document.querySelector(selector)
const canvas=find('canvas'), ctx=canvas.getContext('2d'), paper=find('#screen')
const device=find('#device'), page=find('#page'), message=find('#message'), zoom=find('#zoom')
const scene=find('#scene')
const choices=find("#choices")
const targets=find('#targets')
const inline=document.documentElement.classList.contains('inline')
const shadow=page.attachShadow({mode:'open'})
const images=new Map()
let dispatch, angle=false, start, hide, column
const gray = c => 'rgb('+c+','+c+','+c+')'
const localFonts=new Set()
function font(name,size){
  if(localFonts.has(name)){
    ctx.font=size+'px "'+name+'"'
    return
  }
  if(name.includes('Mono')){
    ctx.font=size+'px monospace'
    return
  }
  ctx.font=(name==='tfont'||name.includes('Bold')?'700 ':'400 ')+size+'px rr'+(name.includes('Serif')?'serif':'sans')
}
function fitText(text,max){
  if(!max||ctx.measureText(text).width<=max) return text
  const chars=Array.from(text)
  let lo=0,hi=chars.length
  while(lo<hi){
    const mid=Math.ceil((hi+lo)/2)
    if(ctx.measureText(chars.slice(0,mid).join('')+'…').width<=max) lo=mid
    else hi=mid-1
  }
  return chars.slice(0,lo).join('')+'…'
}
// Persist the sample publications separately from Kindle accounts. Some
// embedded previews disallow storage, so keep the in-memory defaults too.
const storageKey='reading-room.preview.full-text'
const preferences=new Map()
try{
  for(const key of JSON.parse(localStorage.getItem(storageKey)||'[]')){
    if(/^readingroom_full_text_\d+$/.test(key))preferences.set(key,true)
  }
}catch{}
function saveModes(){
  const modes=[...preferences].filter(([k,v])=>k.startsWith('readingroom_full_text_')&&v)
  try{localStorage.setItem(storageKey,JSON.stringify(modes.map(([key])=>key)))}catch{}
}
const hints={
  'chevron.left':'Back to stories',article:'Show full text for this publication',
  'article.fill':'Use the feed for this publication',text:'Reading settings',
  'chevron.first':'Previous story','chevron.last':'Next story',
  more:'Article actions',check:'Saved to Instapaper',
  'star.empty':'Star article','star.full':'Starred',archive:'Archive article',delete:'Delete article…'
}
let controls=[], labels=[], paintingPage=false
// Mirror the Lua touch areas for keyboard use. All actions still use the
// original tap handler so a simulated device and keyboard stay in sync.
function target(label,x,y,w,h,action='tap'){
  const button=document.createElement('button')
  button.setAttribute('aria-label',label)
  Object.assign(button.style,{left:x+'px',top:y+'px',width:w+'px',height:h+'px'})
  button.onclick=()=>run(action,x+w/2,y+h/2)
  targets.append(button)
}
const host={
  autoDownload:true,
  openBrowser(link){
    const url=new URL(link)
    if(!['https:','http:'].includes(url.protocol))return false
    // The preview has fictional publishers and must stay offline.
    const sampleVideo=url.hostname==='www.youtube.com' && url.searchParams.get('v')==='TrainDemo01'
    if(sampleVideo||/\.(example|invalid)$/.test(url.hostname)){
      const doc=document.implementation.createHTMLDocument('Reading Room · Sample')
      const heading=doc.createElement('h1')
      heading.textContent=sampleVideo?'Across the valley by night train':url.hostname==='rail.example'?'Night train timetable':'The return of the night train'
      doc.body.append(heading,'Sample page for '+link)
      const file=URL.createObjectURL(new Blob([doc.documentElement.outerHTML],{type:'text/html'}))
      window.open(file,'_blank','noopener,noreferrer')
      setTimeout(()=>URL.revokeObjectURL(file),60000)
    }else window.open(url.href,'_blank','noopener,noreferrer')
    return true
  },
  hit(x,y,w,h,holdable,hint){
    if(!choices.hidden)return
    const label=labels.filter(t=>t.x>=x && t.x<x+w && t.y>=y && t.y<y+h).map(t=>t.text).join(' ')
      || (y<5 ? (x===0?'Menu':'Refresh') : x<canvas.width*.25 || x===Math.round(canvas.width*.34)?'Previous page':'Next page')
    target(hint||label,x,y,w,h)
    if(holdable)target('Actions for '+label,x,y,w,h,'hold')
  },
  dialog(title,labels){
    choices.replaceChildren()
    if(title){
      const heading=document.createElement('strong')
      heading.textContent=title
      choices.append(heading)
    }
    labels.split('\n').forEach((label,i)=>{
      const button=document.createElement('button')
      button.textContent=label
      button.onclick=()=>run('choose',i+1)
      choices.append(button)
    })
    choices.hidden=false
  },
  hasFont(name){
    // Browser font APIs can report success even for a fallback family.
    // Check that this specific face wins over two different fallbacks.
    const measure=face=>{
      ctx.font='48px '+face
      return ctx.measureText('A Tale of Two Cities • 0123456789 MWil').width
    }
    const available=measure('"'+name+'",monospace')===measure('"'+name+'",serif')
    if(available)localFonts.add(name)
    return available
  },
  preference(key){return preferences.get(key)},
  savePreference(key,value){
    preferences.set(key,value)
    if(key.startsWith('readingroom_full_text_'))saveModes()
  },
  notice(text){
    clearTimeout(hide)
    message.textContent=text
    hide=setTimeout(()=>message.textContent='',3200)
  },
  rect(x,y,w,h,c,radius){
    ctx.fillStyle=gray(c)
    if(!radius)return ctx.fillRect(x,y,w,h)
    ctx.beginPath()
    ctx.roundRect(x,y,w,h,radius)
    ctx.fill()
  },
  border(x,y,w,h,stroke,c,radius){
    ctx.beginPath()
    ctx.roundRect(x,y,w,h,radius)
    ctx.lineWidth=stroke
    ctx.strokeStyle=gray(c)
    ctx.stroke()
  },
  measure(text,face,size,max){
    font(face,size)
    return Math.round(ctx.measureText(fitText(text,max)).width)
  },
  text(text,face,size,max,x,y,c){
    labels.push({text,x:x+1,y:y+size/2})
    font(face,size)
    ctx.fillStyle=gray(c)
    ctx.textBaseline='middle'
    ctx.fillText(fitText(text,max),x,y+size*.5)
  },
  icon(name,x,y,w,h,dim){
    ctx.save()
    ctx.globalAlpha=dim ? .28 : 1
    ctx.drawImage(images.get(name),x,y,w,h)
    const hint=name==='./instapaper.png'?'Save to Instapaper':
      name.startsWith('./icons/') && hints[name.slice('./icons/'.length,-4)]
    if(paintingPage && hint && !dim){
      controls.push({x:x+w/2,y:y+h/2,size:w,hint})
    }
    ctx.restore()
  },
  headline(title,publisher,height){
    controls.push({hint:title+' · '+publisher,x:canvas.width/2,y:height/2,size:height,width:canvas.width})
  },
  search(){return window.prompt('Search downloaded articles') || ''},
  locate(title){
    for(const heading of column.querySelectorAll('h1,h2,h3,h4,h5,h6')){
      if(heading.textContent.trim()===title)
        return 1+Math.floor((heading.getBoundingClientRect().left-column.getBoundingClientRect().left+.5)/page.getBoundingClientRect().width)
    }
  },
  zoom(){
    const dialog=document.createElement('dialog')
    const image=document.createElement('img')
    image.src=bundle.assets['rail.svg']
    image.alt='Sample illustration'
    image.style.cssText='width:85vw;display:block;cursor:zoom-in'
    image.onclick=()=>{
      image.style.width=image.style.width==='85vw'?'170vw':'85vw'
      image.style.cursor=image.style.width==='85vw'?'zoom-in':'zoom-out'
    }
    const close=document.createElement('button')
    close.textContent='Close'
    close.style.cssText='position:sticky;left:0;top:0'
    close.onclick=()=>dialog.close()
    dialog.append(close,image)
    dialog.onclose=()=>dialog.remove()
    document.body.append(dialog)
    dialog.showModal()
  },
  linkAt(x,y){
    const bounds=page.getBoundingClientRect(),scale=bounds.width/page.offsetWidth
    for(const a of column.querySelectorAll('a[href]')){
      for(const r of a.getClientRects()){
        const dx=bounds.left+x*scale,dy=bounds.top+y*scale
        if(dx>=r.left && dx<=r.right && dy>=r.top && dy<=r.bottom){
          const href=a.getAttribute('href')
          if(!href.startsWith('#'))return href
          const dest=shadow.getElementById(href.slice(1))?.getClientRects()[0]
          if(!dest)return -1
          return Math.floor((dest.left-column.getBoundingClientRect().left+0.5)/bounds.width)
        }
      }
    }
  },
  layout(body,css,fontSize,w,h){
    // Isolate the native reader stylesheet and use browser columns for pages.
    const style=document.createElement('style')
    style.textContent=css.replace(/\bbody\s*\{/g,'.article {')
      .replaceAll('font-family:serif;', 'font-family:rrserif,serif;')
      .replaceAll('font-family:sans-serif;', 'font-family:rrsans,sans-serif;')+
      '.article{column-fill:auto;column-gap:0;overflow-wrap:anywhere}.byline,figcaption,small{font-family:rrsans,sans-serif}'
    column=document.createElement('div')
    column.className='article'
    Object.assign(column.style,{width:w+'px',height:h+'px',fontSize:fontSize+'px',columnWidth:w+'px'})
    column.innerHTML=body.replaceAll('src="rail.svg"','src="'+bundle.assets['rail.svg']+'" width="900" height="315"')
    for(const a of column.querySelectorAll('a[href]'))a.tabIndex=-1
    shadow.replaceChildren(style,column)
    Object.assign(page.style,{display:'block',width:w+'px',height:h+'px'})
    return Math.max(1,Math.round(column.scrollWidth/w))
  },
  page(x,y,n,stroke){
    // Expose the unchanged HTML page through the canvas. Lua paints the
    // selector on top of it, just as it does on the Kindle framebuffer.
    paintingPage=true
    ctx.clearRect(x,y,parseInt(page.style.width),parseInt(page.style.height))
    column.style.webkitTextStrokeWidth=(stroke*.38)+'px'
    Object.assign(page.style,{display:'block',left:x+'px',top:y+'px'})
    column.style.transform='translateX('+(-(n-1)*100)+'%)'
  }
}
function resize(){
  const available=parseFloat(getComputedStyle(document.body).width)
    -parseFloat(getComputedStyle(document.body).paddingLeft)
    -parseFloat(getComputedStyle(document.body).paddingRight)
  const fit=inline ? Math.min(available/canvas.width,960/canvas.height)
    : Math.min(available/canvas.width,Math.max(440,innerHeight-find('header').offsetHeight-find('footer').offsetHeight-20)/canvas.height)
  const scale=Number(zoom.value)||fit
  paper.style.width=canvas.width*scale+'px'
  paper.style.height=canvas.height*scale+'px'
  device.style.transform='scale('+scale+')'
}
function run(action,...args){
  if(!dispatch) return
  const hadFocus=device.contains(document.activeElement)
  targets.replaceChildren()
  labels=[]
  controls=[]
  paintingPage=false
  choices.hidden=true
  try{
    const view=dispatch(action,...args)
    const brightness=preferences.get('brightness')??18
    const warmth=preferences.get('warmth')??0
    const dark=preferences.get('night_mode')
    // Simulate reflected light even with the frontlight at zero.
    paper.style.filter=(dark?'invert(1) ':'')+
      'brightness('+(0.55+brightness/40)+') sepia('+(warmth*brightness/2400)+')'
    if(view==='news'||view==='instapaper')page.style.display='none'
    paper.dataset.view=view
    if(choices.hidden && paintingPage && !targets.childElementCount){
      const bounds=page.getBoundingClientRect(),scale=bounds.width/page.offsetWidth
      for(const a of column.querySelectorAll('a[href]')){
        const r=[...a.getClientRects()].find(r=>r.left>=bounds.left-1 && r.right<=bounds.right+1)
        if(r)target(a.textContent||a.href,page.offsetLeft+(r.left-bounds.left)/scale,
          page.offsetTop+(r.top-bounds.top)/scale,r.width/scale,r.height/scale)
      }
      for(const c of controls.sort((a,b)=>a.x-b.x)){
        const width=c.width||c.size
        target(c.hint,c.x-width/2,c.y-c.size/2,width,c.size)
      }
    }
    if(!choices.hidden)choices.querySelector('button')?.focus({preventScroll:true})
    else if(hadFocus)paper.focus({preventScroll:true})
    scene.value=view
    find('#status').textContent=canvas.width+' × '+canvas.height+' · Sample'
  }catch(error){
    message.textContent=String(error)
    console.error(error)
  }
}
let bootRoom
function reset(view='news'){
  message.textContent=''
  canvas.width=angle?1680:1264
  canvas.height=angle?1264:1680
  resize()
  bootRoom ??= fengari.load(bundle.source,'Reading Room')
  dispatch=bootRoom(host,canvas.width,canvas.height,view)
  run(['article','full'].includes(view)?view:'paint')
  resize()
}
function point(e){
  const b=paper.getBoundingClientRect()
  return [(e.clientX-b.left)*canvas.width/b.width,(e.clientY-b.top)*canvas.height/b.height]
}
paper.onpointermove=e=>{
  if(e.pointerType!=='mouse')return
  const [x,y]=point(e)
  paper.title=controls.find(c=>Math.abs(c.x-x)<(c.width||c.size)/2 && Math.abs(c.y-y)<c.size/2)?.hint||''
}
let pressedAt
paper.oncontextmenu=e=>e.preventDefault()
paper.onpointerdown=e=>{
  if(e.button!==0||choices.contains(e.target))return
  pressedAt=e.timeStamp
  start=point(e)
  paper.setPointerCapture(e.pointerId)
}
paper.onpointercancel=()=>start=null
paper.onpointerup=e=>{
  if(!start)return
  const [x,y]=point(e),dx=x-start[0],dy=y-start[1]
  const direction=Math.abs(dx)>Math.abs(dy)?(dx>0?'east':'west'):(dy>0?'south':'north')
  if(Math.hypot(dx,dy)>55)run('swipe',...start,direction,x)
  else if(e.timeStamp-pressedAt>=550)run('hold',...start)
  else run('tap',x,y)
  start=null
}
document.addEventListener('keydown',e=>{
  if(document.querySelector('dialog[open]')||e.target===zoom||e.target===scene||e.altKey||e.metaKey||e.ctrlKey)return
  if(e.key==='Escape')run('back')
  if(['ArrowLeft','ArrowRight'].includes(e.key)){
    e.preventDefault()
    const next=e.key==='ArrowRight'
    if(e.shiftKey && ['article','full','saved'].includes(paper.dataset.view)){
      run('adjacent',next ? 1 : -1)
    }else run('swipe',canvas.width*.8,canvas.height*.5,next?'west':'east')
  }
})
async function boot(){
  await Promise.all([
    ...Object.entries(bundle.assets).map(async([key,src])=>{
      const i=new Image()
      i.src=src
      await i.decode()
      images.set(key,i)
    }),
    ...['400','700'].flatMap(weight=>['rrsans','rrserif'].map(face=>document.fonts.load(weight+' 24px '+face)))
  ])
  reset(location.hash.slice(1)||'news')
  function refreshClock(){
    if(!document.hidden && choices.hidden && !start && paintingPage && !targets.contains(document.activeElement))run('paint')
    setTimeout(refreshClock,60050-Date.now()%60000)
  }
  setTimeout(refreshClock,60050-Date.now()%60000)
  if(!inline && location.hash==='#full') location.hash='article'
  scene.onchange=()=>{
    const view=scene.value
    if(!inline) location.hash=view==='full'?'article':view
    reset(view)
    paper.focus({preventScroll:true})
  }
  find('#reset').onclick=()=>{
    preferences.clear()
    saveModes()
    if(!inline) location.hash='news'
    reset()
  }
  find('#rotate').onclick=()=>{angle=!angle;reset(scene.value)}
  zoom.onchange=resize
  window.addEventListener('resize',resize)
}
boot().catch(error=>{message.textContent=String(error);console.error(error)})
