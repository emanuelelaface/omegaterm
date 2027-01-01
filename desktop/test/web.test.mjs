import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import * as api from '../ui/web.mjs'

const file=name=>readFileSync(new URL(name,import.meta.url),'utf8')
const classes=new Set(), sockets=[], events=[]
globalThis.document={baseURI:'https://bbs.example/term/',body:{classList:{
  add:c=>classes.add(c), toggle:(c,on)=>on ? classes.add(c) : classes.delete(c)}}}
globalThis.WebSocket=class {
  constructor(url) { this.url=url.href; this.readyState=0; this.sent=[]; sockets.push(this) }
  send(bytes) { this.sent.push(...bytes) }
  close() { this.closed=true }
}
async function list(csv) {
  globalThis.fetch=async()=>({ok:true,text:async()=>csv})
  return api.catalog()
}
api.listen((...event)=>events.push(event))

test('browser edition calls only the BBSes in the list',async()=>{
  const csv=file('../../web/boards.csv')
  assert.equal(await list(csv),csv)
  assert.deepEqual([...classes],['web','single'])
  const known=csv.trim().split('\n')[1].split(',')[2]
  api.dial(1,known)
  assert.equal(sockets[0].url,'wss://bbs.example/term/ws?token='+encodeURIComponent(known))
  api.dial(2,'127.0.0.1:22')
  assert.equal(sockets.length,1)
  assert.equal(sockets[0].closed,true)
  assert.deepEqual(events.splice(0),[[2,'closed','No longer in the list']])
  await list(file('../../directory/boards.csv'))
  assert.deepEqual([...classes],['web'])
  globalThis.fetch=async()=>({ok:false,status:404})
  await assert.rejects(api.catalog(),/404/)
})

test('browser edition passes bytes and reports how a call ended',async()=>{
  await list('group,name,address\r\nC64,Test,test.example:64\r\n')
  const call=()=>{ api.dial(7,'test.example:64'); return sockets.at(-1) }
  let s=call()
  api.send(7,Uint8Array.of(1))
  assert.deepEqual(s.sent,[])
  s.readyState=1
  s.onopen()
  s.onmessage({data:Uint8Array.of(0,254,255).buffer})
  api.send(7,Uint8Array.of(20,255))
  assert.deepEqual(s.sent,[20,255])
  s.onclose({code:1000})
  for (const code of [1011,1006]) { s=call(); s.onopen(); s.onclose({code}) }
  call().onclose({code:1006})
  assert.deepEqual(events.filter(e=>e[1]==='bytes'),[[7,'bytes',Uint8Array.of(0,254,255)]])
  assert.deepEqual(events.filter(e=>e[1]==='closed').map(e=>e[2]),
    ['Connection closed by host','No answer','Connection lost','The web server could not place the call'])
  api.hangup(7)
  assert.equal(sockets.at(-1).closed,true)
})

test('browser edition has every function that the interface uses',()=>{
  const used=new Set(file('../ui/app.mjs').match(/(?<=\bapi\.)\w+/g))
  // Only direct dial and edit need it, and listOnly turns them off
  used.delete('normalize')
  for (const name of used) assert.ok(name in api,name)
  assert.match(file('../ui/index.html'),/connect-src 'self'/)
})
