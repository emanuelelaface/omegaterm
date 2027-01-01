import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import * as net from '../ui/network.mjs'

const sockets=[], events=[]
globalThis.document={baseURI:'https://bbs.example/term/'}
globalThis.WebSocket=class {
  constructor(url) { this.url=url.href; this.readyState=0; this.sent=[]; sockets.push(this) }
  send(bytes) { this.sent.push(...bytes) }
  close() { this.closed=true }
}
async function list(csv) {
  globalThis.fetch=async()=>({ok:true,text:async()=>csv})
  return net.catalog()
}
net.listen((...event)=>events.push(event))

test('only the BBSes in the list are called',async()=>{
  const csv=readFileSync(new URL('../../directory/boards.csv',import.meta.url),'utf8')
  assert.equal(await list(csv),csv)
  const known=csv.trim().split('\n').at(-1).split(',')[2]
  net.dial(1,known)
  assert.equal(sockets[0].url,'wss://bbs.example/term/ws?token='+encodeURIComponent(known))
  net.dial(2,'127.0.0.1:22')
  assert.equal(sockets.length,1)
  assert.equal(sockets[0].closed,true)
  assert.deepEqual(events.splice(0),[[2,'closed','No longer in the list']])
  globalThis.fetch=async()=>({ok:false,status:404})
  await assert.rejects(net.catalog(),/404/)
})

test('bytes pass unchanged and the end of a call has a reason',async()=>{
  await list('group,name,address\r\nC64,Test,test.example:64\r\n')
  const call=()=>{ net.dial(7,'test.example:64'); return sockets.at(-1) }
  let s=call()
  net.send(Uint8Array.of(1))
  assert.deepEqual(s.sent,[])
  s.readyState=1
  s.onopen()
  s.onmessage({data:Uint8Array.of(0,254,255).buffer})
  net.send(Uint8Array.of(20,255))
  assert.deepEqual(s.sent,[20,255])
  s.onclose({code:1000})
  for (const code of [1011,1006]) { s=call(); s.onopen(); s.onclose({code}) }
  call().onclose({code:1006})
  assert.deepEqual(events.filter(e=>e[1]==='bytes'),[[7,'bytes',Uint8Array.of(0,254,255)]])
  assert.deepEqual(events.filter(e=>e[1]==='closed').map(e=>e[2]),
    ['Connection closed by host','No answer','Connection lost','The web server could not place the call'])
  net.hangup()
  assert.equal(sockets.at(-1).closed,true)
})
