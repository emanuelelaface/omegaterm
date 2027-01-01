import test from 'node:test'
import assert from 'node:assert/strict'
import {pages,hint} from '../ui/touch.mjs'
import {keyCode} from '../ui/controls.mjs'
import {Terminal} from '../ui/protocol.mjs'

const encode=text=>[...text].map(ch=>ch==='←' ? 95 : keyCode({key:ch}))
function screen(...bytes) {
  const term=new Terminal(40,{send() {}})
  term.consume(Uint8Array.from([14,...bytes].flatMap(b=>typeof b==='string' ? encode(b) : b)))
  return term.screen
}
const at=(s,x,y)=>hint(s,x+.5,y+.5)?.key

test('the keyboard has rows of 20 units and every PETSCII character',()=>{
  const codes=new Set()
  for (const page of pages) {
    let row=0
    for (const [name,size=2] of page.map(key=>[key].flat())) {
      if (name==='a' || name==='+') { assert.equal(row,0); row=1 }
      row+=size
      if (row===19 && (name==='l' || name==='>')) row=20
      assert.ok(row<=20,name)
      if (row===20) row=0
      if (['Shift','Page','Stop'].includes(name)) continue
      const code=keyCode({key:name==='Space' ? ' ' : name})
      assert.ok(code,name)
      codes.add(code)
    }
    assert.equal(row,0)
  }
  for (let code=32;code<96;code++) assert.ok(codes.has(code),String.fromCharCode(code))
  for (const code of [13,19,20,17,29,145,157,133,134,135,136,137,138,139]) assert.ok(codes.has(code),String(code))
})
test('a tap on a RetroBBS menu presses the letter of the entry',()=>{
  const cap=key=>[18,181,keyCode({key}),182,146]
  const s=screen(13,cap('r'),'Radio Search     ',cap('e'),'ESS POS         ',125,cap('p'),'Podcast Search   ',cap('o'),'CERN OP1 Vistar ',125)
  assert.deepEqual([at(s,1,1),at(s,9,1),at(s,17,1),at(s,21,1),at(s,38,1),at(s,9,2),at(s,30,2)],['r','r','r','e','e','p','o'])
  assert.equal(hint(s,9,1).label,'r Radio Search')
  // The empty row above belongs to the menu. Two rows away is too far
  assert.deepEqual([at(s,9,0),at(s,9,4)],['r',undefined])
})
test('a tap finds named keys, letters in brackets, colored initials and numbered lines',()=>{
  const line=(...bytes)=>screen(13,13,...bytes)
  let s=line('[RETURN]Play  [SPACE]Select')
  assert.deepEqual([at(s,3,2),at(s,10,2),at(s,12,2),at(s,20,2)],['Enter','Enter',undefined,' '])
  s=line('←Back  Up/Dn move')
  assert.deepEqual([at(s,2,2),at(s,10,2)],['←',undefined])
  s=line('(B)Line (M)Msg  [q]uit')
  assert.deepEqual([at(s,4,2),at(s,9,2),at(s,18,2)],['b','m','q'])
  s=line(150,'P',155,'laylist  ',150,'S',155,'huffle')
  assert.deepEqual([at(s,4,2),at(s,13,2)],['p','s'])
  s=line(' H  Hot',13,' P  Popular',13,'> 1 Sunset',13,'2) Files')
  assert.deepEqual([at(s,5,2),at(s,30,3),at(s,0,4),at(s,5,5)],['h','p','1','2'])
  s=line('Space Oddity',13,'A path leads north',13,'3 files')
  assert.deepEqual([at(s,2,2),at(s,3,3),at(s,3,4)],[undefined,undefined,undefined])
})
test('a tap on a full picture is SPACE, on the picture of a split screen nothing',()=>{
  const s=screen(255,146,0,0,254)
  assert.equal(at(s,20,12),' ')
  const split=screen(255,179,140,0,254,255,176,0,3,254,'Press [RETURN] to play')
  assert.deepEqual([at(split,20,5),at(split,9,15)],[undefined,'Enter'])
})
