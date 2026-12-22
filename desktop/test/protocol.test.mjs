import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {address} from '../network.cjs'
import {directory,keyCode} from '../ui/controls.mjs'
import {Terminal,id,crc16} from '../ui/protocol.mjs'
import {fonts} from '../ui/font.mjs'
import {Synth} from '../ui/audio.mjs'

const q=[255,162,254], pos=[255,180,254]
const cmd=(...args)=>[255,...args,254]
const mem=(addr,data)=>[255,128,addr&255,addr>>8,130,data.length&255,data.length>>8,...data,254]
const repeated=(n,arr)=>Array.from({length:n},()=>arr).flat()
function session(cols=40, io={}) {
  const tx=[]
  const term=new Terminal(cols,{send:bytes=>tx.push(...bytes),...io})
  function feed(input, step=1) {
    const bytes=Uint8Array.from(input)
    for (let i=0;i<bytes.length;i+=step) {
      const part=bytes.subarray(i,i+step)
      assert.equal(term.consume(part),part.length)
    }
  }
  return {tx,term,feed,s:term.screen}
}

test('directory snapshot, empty slots, persistent overrides and address grammar',()=>{
  const csv=readFileSync(new URL('../../directory/boards.csv',import.meta.url),'utf8')
  const rows=directory(csv)
  assert.equal(rows.length,160)
  assert.equal(rows.filter(b=>address(b.address)).length,116)
  assert.equal(rows[125].key,'Personal')
  assert.equal(directory(csv,{125:{name:'Example',address:'localhost'}})[125].name,'Example')
  for (const bad of ['','tcp://host','foo:','foo:0','bad:65536','a:b:c','aaa b','[127.0.0.1]','a/b','a\0b'])
    assert.equal(address(bad),null)
  assert.equal(address('ATDT192.168.1.1').label,'192.168.1.1:6400')
  assert.equal(address('atd bbs.example:444').host,'bbs.example')
  assert.equal(address('ATD1.EXAMPLE.NET:23').host,'ATD1.EXAMPLE.NET')
  assert.equal(address('atdrive.tld').host,'atdrive.tld')
  assert.equal(address('[::1]:6502').host,'::1')
})
test('keyboard uses PETSCII, Backspace detection and shifted Return',()=>{
  for(const [key,expected] of [['a',65],['Z',218],['Backspace',20],['Enter',13],['F1',133],['ArrowUp',145],['Escape',null]])
    assert.equal(keyCode({key}),expected)
  assert.equal(keyCode({key:'Enter',shiftKey:true}),10)
  assert.equal(keyCode({key:'2',ctrlKey:true}),5)
  assert.deepEqual(fonts.map(f=>f.length),[1024,1024])
})
for (const cols of [40,80]) {
  test(cols+' columns, cursor, screen codes, row fill, window scroll and editing',()=>{
    const {feed,s,tx}=session(cols)
    feed([...cmd(164,1),147,142,5,18,65,146,193,160,29,20])
    assert.deepEqual([...s.chars.slice(0,4)],[129,65,96,32])
    assert.equal(s.inks[0],1)
    feed([...cmd(181,4,8),255,176,cols-1,2,65,...pos,...cmd(177,4,133),...cmd(182,255)])
    assert.deepEqual(tx,[2,cols,25,0,3])
    assert.equal(s.chars[5*cols],133)
    assert.equal(s.chars[4*cols],32)
    assert.equal(s.chars[0],129)
    feed([...cmd(182,1),...cmd(176,cols-1,0),20,...cmd(176,0,0),65,66,157,148,67,20])
    assert.deepEqual([...s.chars.slice(cols*4,cols*4+3)],[1,2,133])
    feed([...cmd(181,1,1),147,...Array(cols+1).fill(90),...pos])
    assert.equal(s.chars[cols],26)
    assert.deepEqual(tx.slice(-2),[1,0])
  })
  test(cols+' columns, 40,000 bytes including markers, fragmented and coalesced commands',()=>{
    const data=Array.from({length:40000},(_,i)=>i&255)
    const input=[...q,...cmd(163,130),...cmd(163,133),...cmd(163,213),
      ...cmd(164,2),...cmd(164,6),...mem(0x801,data),...q]
    for (const step of [1,3,111,65536]) {
      const {feed,tx,term}=session(cols)
      feed(input,step)
      assert.equal(id.length,24)
      assert.equal(String.fromCharCode(...id.slice(0,22)).trim(),'RTOMEGATERM 1.0 UCI')
      assert.deepEqual(tx,[...id,2,25,128,1,0,2,0,17,...id])
      assert.deepEqual([...term.program],[1,8,...data])
    }
  })
}
test('invalid memory range is drained, preserving the next reply',()=>{
  const {feed,s,tx}=session()
  feed([...mem(0xd400,[255,162,254]),...cmd(163,130)])
  assert.equal(s.ram[0xd400],0)
  assert.deepEqual(tx,[2])
})
test('multicolor, split, high resolution and text have distinct rendered pixels',()=>{
  const {feed,s}=session(80)
  feed([65,...mem(0x2000,[0x1b]),...mem(0x400,[0x12]),...mem(0xd800,[3]),...cmd(146,0,6,0)])
  const pixels=new Uint32Array(640*200)
  s.paint(pixels,false)
  assert.equal(new Set(pixels.slice(0,16)).size,4)
  assert.equal(pixels[3],pixels[0])
  feed([...cmd(179,138,0x24),65])
  assert.equal(s.chars[10*80],1)
  s.paint(pixels,false)
  assert.notEqual(pixels.at(-1),pixels[0])
  feed([...cmd(179,0,0),...cmd(145,0,0)])
  s.paint(pixels,false)
  assert.equal(new Set(pixels.slice(0,16)).size,2)
  feed(cmd(144,0,0,0))
  assert.equal(s.mode,0)
  assert.equal(s.chars[0],1)
})
test('graphics primitives and bounded fill',()=>{
  const {feed,s}=session()
  feed([...cmd(146,0,0,0),...cmd(153,1,8),...cmd(152),...cmd(156,1,5,0,5,0,40,0,40,0,0),
    ...cmd(158,2,6,0,6,0),...cmd(155,3,5,0,5,0,40,0,40,0),...cmd(154,2,1,0,1,0),
    ...cmd(157,1,60,0,60,0,10,0,10,0)])
  assert.equal(s.point(1,1),2)
  assert.equal(s.point(20,20),3)
  assert.equal(s.point(20,21),2)
  assert.equal(s.point(45,45),0)
  assert.equal(s.point(70,60),1)
  assert.equal(s.matrix[0]>>4,8)
})
test('PCM handles binary FF and FE, SID order and 50/100 synchronization',()=>{
  const samples=[], frames=[]
  const {feed,tx}=session(40,{audio:{begin(){},pcm:b=>samples.push(b&15,b>>4),frame:(_,w)=>frames.push(w),end(){}}})
  feed([255,131,18,255,254,0,0,254,255,133,...Array.from({length:25},(_,i)=>24-i),
    132,...repeated(155,[5,0,0,0,1,10,255]),0,...q],23)
  assert.deepEqual(samples,[2,1,15,15,14,15])
  assert.equal(frames.length,155)
  assert.deepEqual(frames[0],[[24,10]])
  assert.deepEqual(tx,[1,1,...id])
})
test('cancel streaming and drain remaining bytes',()=>{
  const {term,feed,tx}=session()
  feed([255,131])
  term.stopAudio()
  feed([255,254,90,0,254,...q])
  assert.deepEqual(tx,[255,...id])
})
test('SID synthesis returns audible finite samples at 50 Hz',()=>{
  const a=new Synth().render(0,[[1,32],[4,33],[6,240],[24,15]])
  assert.equal(a.length,882)
  assert.ok(a.every(Number.isFinite) && a.some(v=>Math.abs(v)>0.1))
})
test('file prompt pauses input, CRC retry, save once, preserve tail',()=>{
  assert.equal(crc16(Buffer.from('123456789')),0x29b1)
  const data=Array.from({length:256},(_,i)=>i)
  const crc=crc16(data)
  const files=[]
  const {term,tx}=session(40,{offer:name=>assert.equal(name,'ABC.prg'),save:(name,b)=>files.push([name,...b])})
  const bytes=Uint8Array.from([255,134,240,65,66,67,0,1,0,0,0,...data,
    1,0,crc>>8,crc&255,...data,0,0,0,0,0,0,...q])
  const at=term.consume(bytes)
  assert.equal(at,7)
  assert.equal(tx.length,0)
  term.accept(true)
  assert.equal(term.consume(bytes,at),bytes.length)
  assert.deepEqual(files,[['ABC.prg',...data]])
  assert.deepEqual(tx,[129,170,129,...id])
})
test('file decline or oversized block never writes to disk',()=>{
  for (const ok of [false,true]) {
    const {feed,tx,term}=session(40,{offer(){},save:()=>assert.fail()})
    feed([255,134,0,65,0])
    term.accept(ok)
    if (ok) feed([1,1,0,0,...Array(257).fill(255)])
    feed([0,0,0,0,0,0,...q])
    assert.deepEqual(tx,ok?[129,66,...id]:[66,...id])
  }
})
