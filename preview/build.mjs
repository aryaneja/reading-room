import {readdirSync, readFileSync, writeFileSync, mkdirSync, watch} from 'node:fs'
import {resolve} from 'node:path'
import {spawn} from 'node:child_process'
import {source, plugin, read} from './source.mjs'

const uri = (file,type) => 'data:'+type+';base64,'+readFileSync(file).toString('base64')
const output=resolve('dist/Reading Room.html')
function build(){
  const assets={}
  const icons=readdirSync(plugin+'/icons').filter(f=>f.endsWith('.svg')).map(f=>'icons/'+f)
  for(const name of ['newsblur.png','instapaper.png','reload.svg',...icons]){
    assets['./'+name]=uri(plugin+'/'+name,name.endsWith('png')?'image/png':'image/svg+xml')
  }
  assets['rail.svg']=uri('preview/rail.svg','image/svg+xml')
  let fonts=''
  for(const face of ['sans','serif']) for(const weight of [400,700]){
    const file='node_modules/@fontsource/noto-'+face+'/files/noto-'+face+'-latin-'+weight+'-normal.woff2'
    fonts+='@font-face{font-family:rr'+face+';font-weight:'+weight+';src:url('+uri(file,'font/woff2')+') format("woff2")}\n'
  }
  const licenses=['fengari','fengari-web','fengari-interop','@fontsource/noto-sans','@fontsource/noto-serif']
    .map(name=>name+'\n'+read('node_modules/'+name+'/LICENSE')).join('\n')
  const engine=read('node_modules/fengari-web/dist/fengari-web.js').replace(/\/\/# sourceMappingURL=.*/g,'')
    // Use equivalent static functions for Fengari's two interop helpers
    // so a local file never needs permission for dynamic JS evaluation.
    .replace('Function("return ()=>void 0;")', '(()=>()=>void 0)')
    .replace('Function("t","k","delete t[k]")', '((t,k)=>{Reflect.deleteProperty(t,k)})')
  const data=JSON.stringify({assets,source:source(),licenses}).replaceAll('<','\\u003c')
  const html=read('preview/index.html')
    .replace('/* fonts */',()=>fonts)
    .replace('/* engine */',()=>engine)
    .replace('/* client */',()=> 'const bundle='+data+';\n'+read('preview/client.js'))
  mkdirSync('dist',{recursive:true})
  writeFileSync(output,html)
  writeFileSync('dist/inline.html',html.replace('<html lang="en">','<html lang="en" class="inline">'))
  console.log('Built',output)
}
build()
if(process.argv.includes('--open')){
  const command=process.platform==='darwin'?'open':process.platform==='win32'?'explorer.exe':'xdg-open'
  spawn(command,[output],{stdio:'inherit'})
}
if(process.argv.includes('--watch')){
  let timer
  for(const path of [plugin,plugin+'/icons','preview']) watch(path,()=>{
    clearTimeout(timer)
    timer=setTimeout(()=>{try{build()}catch(error){console.error(error.message)}},120)
  })
}
