// Disposable managed browser only. The fixture intercepts every request.
import { chromium } from 'playwright'
import { buildSync } from 'esbuild'
import assert from 'node:assert/strict'

const code = buildSync({
  stdin: { resolveDir: process.cwd(), loader: 'tsx', contents: `
    import {createRoot} from 'react-dom/client'
    import {useState} from 'react'
    import {QueryClient,QueryClientProvider} from '@tanstack/react-query'
    import {LinkedInDraftText} from './src/components/compose/LinkedInDraftText'
    function App(){
      const [value,change]=useState('@[Example](mention:11111111-1111-4111-8111-111111111111) welcomes Jo Lee')
      window.markup=value
      return <LinkedInDraftText workspaceId="test" value={value} change={change}/>
    }
    createRoot(document.getElementById('app')).render(
      <QueryClientProvider client={new QueryClient()}><App/></QueryClientProvider>)
  ` },
  alias: {'@':process.cwd()+'/src'}, jsx:'automatic',
  define: {'import.meta.env':JSON.stringify({VITE_API_URL:'/v1'})}, bundle:true, write:false,
}).outputFiles[0].text
const profiles = [
  {name:'Example',id:'11111111-1111-4111-8111-111111111111',kind:'organization',identities:{linkedin_urn:'urn:li:organization:123'}},
  {name:'Jo Lee',id:'22222222-2222-4222-8222-222222222222',kind:'person',identities:{linkedin_urn:'urn:li:person:jo'}},
]
const browser = await chromium.launch()
try {
  for (const width of [390,1280]) {
    const page = await browser.newPage({viewport:{width,height:760}})
    page.setDefaultTimeout(5000)
    const errors = [], posts = []
    page.on('pageerror', e => errors.push(e.message))
    await page.route('**/*', route => {
      const req = route.request()
      if (req.url()==='http://fixture/') return route.fulfill({contentType:'text/html',body:'<div id="app"></div>'})
      if (new URL(req.url()).pathname!=='/v1/workspaces/test/mentions') {
        errors.push(req.url())
        return route.abort()
      }
      if (req.method()==='POST') {
        posts.push(req.postDataJSON())
        return route.fulfill({json:{data:profiles[1]}})
      }
      return route.fulfill({json:{data:profiles}})
    })
    await page.goto('http://fixture/')
    await page.addScriptTag({content:code})
    const editor = page.getByRole('textbox').first()
    await page.getByText('LinkedIn tags: @Example',{exact:true}).waitFor()
    assert.equal(await editor.inputValue(),'Example welcomes Jo Lee')
    await editor.focus()
    await page.keyboard.press('Control+End')
    for (let i=0;i<6;i++) await page.keyboard.press('Shift+ArrowLeft')
    const profile='https://www.linkedin.com/in/jo'
    await page.getByLabel('LinkedIn link for Jo Lee').fill(profile)
    await page.getByRole('button',{name:'Verify and tag'}).click()
    await page.getByText('LinkedIn tags: @Example, @Jo Lee').waitFor()
    await editor.focus()
    await page.keyboard.press('Control+Home')
    await page.keyboard.insertText('Update: ')
    assert.equal((await page.evaluate(()=>window.markup)).match(/mention:/g).length,2)
    assert.deepEqual(posts,[{key:'linkedin',name:'Jo Lee',profile}])
    assert.deepEqual(errors,[])
    console.log('PASS',width)
    await page.close()
  }
} finally {
  await browser.close()
}
