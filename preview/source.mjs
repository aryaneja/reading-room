import {readFileSync} from 'node:fs'

export const plugin = 'koreader/plugins/readingroom.koplugin'
export const read = path => readFileSync(path, 'utf8')
export function modules() {
  // Each reset gets fresh modules, just like a KOReader restart.
  const files = ['fixtures','main','readingroom_ui','readingroom_links','readingroom_offline','readingroom_device','readingroom_display','readingroom_sites','readingroom_library','readingroom_instapaper','readingroom_news_request','readingroom_news','readingroom_fonts','readingroom_weight','readingroom_html','readingroom_queue','readingroom_cache','readingroom_images','readingroom_tables','readingroom_reader_tools','readingroom_article']
  return files.map(name => {
    const path = name === 'fixtures' ? 'preview' : plugin
    return `package.loaded.${name}=nil
package.preload.${name}=function(...)
${read(path+'/'+name+'.lua')}
end\n`
  }).join('')
}

export function source() {
  return modules() + read('preview/runtime.lua')
}
