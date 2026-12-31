import assert from 'node:assert/strict'
import fengari from 'fengari-web'
import {source} from './source.mjs'

const boot = fengari.load(source(), 'reading-room')
for (const [width,height] of [[1264,1680],[1680,1264],[758,1024]]) {
  let labels, content, size, page, hasPicture, styles
  const host = {
    measure: (text,face,sz,limit) => Math.min(text.length*sz*.53,limit ?? width),
    text: text => labels.push(text),
    rect(x,y,w,h) {
      assert(x>=0 && y>=0 && x+w<=width+1 && y+h<=height+1)
    },
    border(){}, icon(){}, notice:assert.fail,
    layout(html,css,font) {
      content=html
      styles=css
      size=font
      hasPicture=html.includes('src="rail.svg"')
      return html.includes('Breakfast at the border') ? 3 : 1
    },
    page(x,y,n) { page=n }
  }
  const dispatch=boot(host,width,height)
  const scale=Math.min(width/1000,height/880)
  const w=width/scale,h=height/scale,body=h-220,row=body/Math.floor(body/64)
  const col=Math.min(425,Math.round(w*.34))
  function send(action,x=0,y=0,dir) {
    labels=[]
    return dispatch(action,x*scale,y*scale,dir)
  }
  const tap=(x,y)=>send('tap',x,y)
  const storyStep=step=>tap(step>0?w-60:60,h-38)
  const publisher=i=>tap(60,148+row*(i+.5))
  assert.equal(send('paint'),'news')
  assert(labels.includes('The return of the night train'))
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
  tap(45,45)
  assert(labels.filter(l=>l==='Weekend Review').length===1)
  tap(col-25,112)
  assert(labels.filter(l=>l==='Weekend Review').length===2)
  tap(col-113,112)
  publisher(2)
  assert.equal(tap(w-90,200),'article')
  assert(!hasPicture && !content.includes('Breakfast at the border'))
  tap(w-300,45)
  assert(hasPicture)
  tap(w*.4+70,45)
  assert(content.includes('Breakfast at the border'))
  const before=size
  tap(w-55,45)
  assert(labels.includes('Typeface') && labels.includes('Bold'))
  const span=(w-241)/3
  tap(207+span*1.5,140)
  assert(styles.includes('font-family:sans-serif;'))
  tap(207+span*2.5,140)
  assert(styles.includes('font-family:monospace;'))
  tap(207+span*2.5,218)
  assert(styles.includes('line-height:1.62;'))
  tap(207+span*1.5,296)
  assert(size>before)
  tap(207+span*2.5,296)
  assert(styles.includes('font-weight:bold;'))
  send('back')
  assert(!labels.includes('Typeface'))
  send('swipe',500,300,'west')
  assert.equal(page,2)
  tap(w*.34,h-38)
  assert.equal(page,1)
  const first=content
  storyStep(-1)
  assert.equal(content,first)
  storyStep(1)
  assert(content.includes('What makes a library'))
  assert(styles.includes('font-family:monospace;') && size>before)
  storyStep(-1)
  assert.equal(content,first)
  for(let i=2;i<=15;i++){
    const old=content
    assert.equal(storyStep(1),'article')
    assert.notEqual(content,old)
  }
  assert(content.includes('oldest bridge'))
  const last=content
  storyStep(1)
  assert.equal(content,last)
  storyStep(-1)
  assert(content.includes('art of repairing'))
  assert.equal(tap(45,45),'news')
  assert(labels.includes('Page '+Math.ceil(14/Math.floor(body/122))))
  assert.equal(tap(45,45),'home')
  assert(labels.includes('Reading Room'))
  const homeScale=Math.min(width/1000,height/(height<width*1.15?1080:1220))
  assert.equal(tap((width/2-220*homeScale)/scale,455*homeScale/scale),'news')
  // Jump straight into the last item of a batch. Reading it shifts
  // the start of the next batch in NewsBlur's unread-only results.
  const fresh=boot(host,width,height)
  fresh('paint')
  const rows=Math.floor(body/122)
  for(let i=0;i<Math.floor(9/rows);i++)fresh('swipe',width*.8,height*.5,'west')
  fresh('tap',width*.8,(148+(9%rows+.5)*body/rows)*scale)
  assert(content.includes('very slow walk'))
  fresh('tap',width-60*scale,height-38*scale)
  assert(content.includes('How to move a museum'))
  fresh('tap',60*scale,height-38*scale)
  assert(content.includes('very slow walk'))
  console.log('Passed',width,height)
}
