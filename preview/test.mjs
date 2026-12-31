import assert from 'node:assert/strict'
import fengari from 'fengari-web'
import {source} from './source.mjs'

const boot = fengari.load(source(), 'reading-room')
for (const [width,height] of [[1264,1680],[1680,1264],[758,1024]]) {
  let labels, content, size, page, hasPicture
  const host = {
    measure: (text,face,sz,limit) => Math.min(text.length*sz*.53,limit ?? width),
    text: text => labels.push(text),
    rect(x,y,w,h) {
      assert(x>=0 && y>=0 && x+w<=width+1 && y+h<=height+1)
    },
    border(){}, icon(){}, notice:assert.fail,
    layout(html,css,font) {
      content=html
      size=font
      hasPicture=html.includes('src="rail.svg"')
      return html.includes('Breakfast at the border') ? 3 : 1
    },
    page(x,y,n) { page=n }
  }
  const dispatch=boot(host,width,height)
  const scale=Math.min(width/1000,height/880)
  const w=width/scale, body=height/scale-220, row=body/Math.floor(body/64)
  function send(action,x=0,y=0,dir) {
    labels=[]
    return dispatch(action,x*scale,y*scale,dir)
  }
  assert.equal(send('paint'),'news')
  assert(labels.includes('The return of the night train'))
  send('tap',60,148+row*3.5)
  assert(labels.includes('The curious economics of a corner shop'))
  send('tap',60,148+row*2.5)
  assert.equal(send('tap',w-90,200),'article')
  assert(!hasPicture && !content.includes('Breakfast at the border'))
  send('tap',w-300,45)
  assert(hasPicture)
  send('tap',w*.4+70,45)
  assert(content.includes('Breakfast at the border'))
  const before=size
  send('tap',w-40,45)
  assert(size>before)
  send('swipe',500,300,'west')
  assert.equal(page,2)
  assert.equal(send('tap',45,45),'news')
  assert.equal(send('tap',45,45),'home')
  assert(labels.includes('Reading Room'))
  const homeScale=Math.min(width/1000,height/(height<width*1.15?1080:1220))
  assert.equal(send('tap',(width/2-220*homeScale)/scale,455*homeScale/scale),'news')
  console.log('Passed',width,height)
}
