// The page in a real browser, with real keys and a real WebSocket. This file
// stands in for the web server, the gateway and the BBS. It opens the installed
// Chrome. Set CHROME to the path of another Chromium browser to use that one.
import http from 'node:http'
import {once} from 'node:events'
import {readFile} from 'node:fs/promises'
import assert from 'node:assert/strict'
import {chromium} from 'playwright-core'
import {WebSocketServer} from 'ws'
import {crc16} from '../ui/protocol.mjs'

const types={html:'text/html',css:'text/css',mjs:'text/javascript',png:'image/png',csv:'text/csv'}
const list=new URL('../../directory/boards.csv',import.meta.url)
let status={name:'Omega64 BBS',online:2,visits:1234}
const server=http.createServer(async(req,res)=>{
  const name=req.url.slice(1) || 'index.html'
  try {
    if (name==='bbs.json') return res.writeHead(200,{'Content-Type':'application/json'}).end(JSON.stringify(status))
    const body=await readFile(name==='boards.csv' ? list : new URL('../ui/'+name,import.meta.url))
    res.writeHead(200,{'Content-Type':types[name.split('.').at(-1)]}).end(body)
  } catch { res.writeHead(404).end() }
})
const gateway=new WebSocketServer({server,path:'/ws'})
server.listen(0,'127.0.0.1')
await once(server,'listening')

const browser=await chromium.launch(process.env.CHROME ? {executablePath:process.env.CHROME} : {channel:'chrome'})
const timeout=setTimeout(()=>{ console.error('Smoke test timed out'); process.exit(1) },60000)
const failures=[]
async function open(options) {
  const page=await browser.newPage(options)
  page.on('pageerror',e=>failures.push(e.message))
  page.on('console',m=>{ if (m.type()==='error') failures.push(m.text()) })
  return page
}
const page=await open({viewport:{width:1000,height:760}})
const key=k=>page.keyboard.press(k)
// Whether the page leaves a key to the browser
const free=key=>page.evaluate(key=>document.activeElement.dispatchEvent(
  new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true})),key)
const text=selector=>page.locator(selector).textContent()
const wait=(selector,value)=>page.waitForFunction(([s,v])=>{
  const el=document.querySelector(s)
  return !el.hidden && el.textContent.includes(v)
},[selector,value])
const ready=()=>page.waitForFunction(()=>document.querySelectorAll('.board').length===5)

// One call. The gateway receives the address of the BBS in the token
async function answer(dial) {
  const incoming=once(gateway,'connection')
  await (typeof dial==='string' ? key(dial) : dial())
  const [socket,request]=await incoming
  const rx=[]
  socket.on('message',data=>rx.push(...data))
  return {socket, token:new URL(request.url,'http://localhost').searchParams.get('token'),
    send:(...bytes)=>socket.send(Uint8Array.from(bytes.flat())),
    async expect(...bytes) {
      bytes=bytes.flat()
      for (let i=0;i<300 && rx.length<bytes.length;i++) await new Promise(done=>setTimeout(done,10))
      assert.deepEqual(rx.splice(0,bytes.length),bytes)
    }}
}

await page.goto('http://127.0.0.1:'+server.address().port+'/')
await ready()
// The callers of the BBS of this server, only in its own row
const callers=text=>page.waitForFunction(text=>(document.querySelector('.callers')?.textContent ?? '')===text,text)
const refresh=()=>page.evaluate(()=>document.dispatchEvent(new Event('visibilitychange')))
await callers('2 online 1,234 visits')
assert.equal(await text('.board:has(.callers) b'),'Omega 64 BBS')
await key('ArrowRight')
await callers('')
await key('ArrowLeft')
await callers('2 online 1,234 visits')
status={...status,online:0,visits:1235}
await refresh()
await callers('0 online 1,235 visits')
status={...status,name:'Another one'}
await refresh()
await callers('')
const pages=await text('#pageCount')
await key('ArrowLeft')
assert.equal(await text('#page'),pages)
assert.deepEqual([await free('F5'),await free('Home')],[true,false])
await page.locator('footer a').focus()
assert.equal(await free('Enter'),true)
await page.evaluate(()=>document.activeElement.blur())
await key('Home')
await key('s')
await page.locator('input').fill('solidstate')
await page.locator('.option').first().click()
assert.equal(await text('.selected b'),'SolidState')
const address=await text('.selected small')
await key('c')
await page.reload()
await ready()
assert.equal(await page.locator('#col80').getAttribute('aria-pressed'),'true')
await key('s')
await page.locator('input').fill('solidstate')
await page.locator('.option').first().click()

let bbs=await answer('Enter')
assert.equal(bbs.token,address)
await wait('#state','Connected')
await key('Backspace')
await bbs.expect(20)
assert.equal(await free('F5'),false)
await bbs.expect(135)
bbs.send(255,162,254,255,164,1,254,147,142,5,255,176,79,5,88,255,180,254)
await bbs.expect([...Buffer.from('RTOMEGATERM 1.0 UCI'.padEnd(22))],0,8,2,80,25,0,6)
await page.waitForFunction(()=>{
  const screen=document.getElementById('screen')
  return screen.width===640 && screen.getContext('2d').getImageData(632,40,8,8).data.some((v,i)=>i%4===0 && v===255)
})
// Check the real Web Audio samples of a SID stream without a volume write
await page.evaluate(()=>{
  globalThis.peak=0
  const copy=AudioBuffer.prototype.copyToChannel
  AudioBuffer.prototype.copyToChannel=function(samples,...rest) {
    for (const v of samples) peak=Math.max(peak,Math.abs(v))
    return copy.call(this,samples,...rest)
  }
})
bbs.send(255,132,7,0,0,0,82,32,33,240,255,Array(49).fill([4,0,0,0,0,255]).flat())
await bbs.expect(1)
await wait('#progress','reSIDfp')
await page.waitForFunction(()=>peak>0.01)
await key(' ')
bbs.send(0,255,163,132,254)
await bbs.expect(0)
// SID04 selects 22 kHz, SID03 16 kHz. The records are digital silence
bbs.send(255,163,135,254,255,163,136,254,255,136,2)
await bbs.expect(1,1,45)
const record=Array(768).fill(0x37), last=[...record.slice(0,767),255]
bbs.send(record.slice(0,45))
bbs.send(record.slice(45))
await bbs.expect(1)
await wait('#progress','Mahoney 22 kHz')
await key(' ')
await bbs.expect(255)
bbs.send(record,last,254,255,163,130,254)
await bbs.expect(0,2)
bbs.send(255,135,1)
await bbs.expect(62)
bbs.send(record,record,last)
await bbs.expect(1,1,0)
bbs.send(254)
await page.waitForFunction(()=>document.getElementById('progress').hidden)
// Decline a file, then accept one and compare the download
bbs.send(255,134,240,65,66,67,0)
await page.locator('#actions button',{hasText:'Decline'}).click()
await bbs.expect(66)
bbs.send(0,0,0,0,0,0)
bbs.send(255,134,240,65,66,67,0)
const download=page.waitForEvent('download')
await page.locator('#actions .primary').click()
await bbs.expect(129)
const block=Uint8Array.from({length:256},(_,i)=>i), crc=crc16(block)
bbs.send(1,0,crc>>8,crc&255,[...block])
await bbs.expect(129)
bbs.send(0,0,0,0)
const file=await download
assert.match(file.suggestedFilename(),/^ABC\./i)
assert.deepEqual(new Uint8Array(await readFile(await file.path())),block)
await wait('#notice','Saved')

const closed=once(bbs.socket,'close')
await key('Escape')
await closed
assert.equal(await page.locator('#home').isVisible(),true)
bbs=await answer('r')
assert.equal(bbs.token,address)
await wait('#state','Connected')
bbs.send(255,131,254,253,17)
await wait('#progress','PCM')
await key(' ')
await bbs.expect(255)
await key('Control+F1')
assert.equal(await page.locator('#home').isVisible(),true)
bbs=await answer('r')
bbs.send(72,73)
await wait('#stats','2 B')
bbs.socket.close(1000)
await wait('#progress','Connection closed by host')
await key('Escape')
bbs=await answer('r')
bbs.socket.close(1011)
await wait('#notice','No answer')
assert.equal(await page.locator('#keyboard').isVisible(),false)

// A phone, as far as Chrome can simulate one
const phone=await open({viewport:{width:390,height:664},hasTouch:true,isMobile:true})
const visible=selector=>phone.locator(selector).isVisible()
async function tap(...names) {
  for (const name of names) await phone.locator(`#keys [data-key="${name}"]`).tap()
}
const spot=async(x,y)=>{
  const box=await phone.locator('#screen').boundingBox()
  await phone.touchscreen.tap(box.x+(x+.5)*box.width/40,box.y+(y+.5)*box.height/25)
}
await phone.goto('http://127.0.0.1:'+server.address().port+'/')
bbs=await answer(()=>phone.locator('.board').first().tap())
await phone.waitForFunction(()=>document.getElementById('state').textContent==='Connected')
await tap('Backspace','a','Shift','a','a','ArrowDown','←','Space','Enter')
await bbs.expect(20,65,193,65,17,95,32,13)
await tap('Page','@','£','Stop','Page')
await phone.locator('#keys [data-key=Shift]').dblclick()
await tap('b','c','Shift','d')
await bbs.expect(64,92,3,194,195,68)
// Keys a thumb can hit, and nothing outside the page
const box=await phone.locator('#keys [data-key=q]').boundingBox()
assert.ok(box.width>32 && box.height>38,JSON.stringify(box))
assert.deepEqual(await phone.evaluate(()=>[document.documentElement.scrollWidth,document.documentElement.scrollHeight]),[390,664])
bbs.send(147,14,13,18,181,82,182,146,[...Buffer.from('ADIO SEARCH   ')],18,181,69,182,146,[...Buffer.from('XIT')],13,[...Buffer.from('[')],210,197,212,213,210,206,[...Buffer.from(']PLAY')])
await phone.waitForTimeout(300)
await spot(8,1)
await spot(21,1)
await spot(3,2)
await spot(30,9)
await bbs.expect(82,69,13)
assert.equal(await visible('#keys'),true)
await phone.setViewportSize({width:750,height:342})
await phone.waitForFunction(()=>document.getElementById('keys').hidden)
await phone.locator('#keyboard').tap()
await tap('z')
await bbs.expect(90)
await phone.locator('#keyboard').tap()
assert.equal(await visible('#keys'),false)
await phone.locator('#hangup').tap()
assert.equal(await visible('#home'),true)
// On its side the list stays above the two bars
assert.ok(await phone.evaluate(()=>document.querySelector('.board:last-child').getBoundingClientRect().bottom<=
  document.querySelector('.commands').getBoundingClientRect().top))
assert.deepEqual(failures,[])
await browser.close()
gateway.close()
server.close()
clearTimeout(timeout)
console.log('PASS browser · directory, persistence, WebSocket, PETSCII, Turbo56K, reSIDfp, Mahoney 22/16 kHz, audio cancel, file download, hang up, redial, closed and unanswered calls, keys and taps on a phone')
