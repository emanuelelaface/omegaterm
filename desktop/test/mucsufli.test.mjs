import {test} from 'node:test'
import assert from 'node:assert/strict'
import {Terminal} from '../ui/protocol.mjs'
import {decodeField,renderMuc,SIZE,WIDTH} from '../ui/mucsufli.mjs'

const image=new Uint8Array(SIZE)
image.set([2,4,3,7,9,10,11, 6,5,8,7,9,10,11])
image[14]=0x19
image[14+70]=0x80
image[14+35]=0x72
image[14+140]=0x6c
image[14+155]=0x6c
image[14+170]=0x3e
image[14+182*170]=0x17
image[14+183*170]=0x11
image[200]=255
image[201]=254

function packet(data,view=0,version=1) {
  return Uint8Array.from([255,0x93,version,view,data.length&255,data.length>>8,...data,254])
}

test('line order, hires priority, both palettes, expanded sprites and 2-dot displacement',()=>{
  const a=decodeField(image,0),b=decodeField(image,1),p=WIDTH*91
  assert.deepEqual([a[0],a[p],a[p+1],a[p+WIDTH],a[183*WIDTH]],[7,1,9,14,1])
  assert.deepEqual([a[p+8],a[p+11],a[p+12],a[p+16],a[p+20]],[2,2,3,4,0])
  assert.deepEqual([b[p],b[p+8],b[p+10],b[p+14],b[p+18]],[2,0,6,8,5])
  assert.equal(decodeField(image,0,false)[p+8],0)
  const fg=image.slice()
  fg[14+1]=0xd0
  fg[14+71]=128
  assert.equal(decodeField(fg,0)[p+8],13)
  assert.throws(()=>decodeField(image.subarray(1),0))
})

for (const cols of [40,80]) {
  test('negotiation, fragmented picture, RAM intact, switch to text / split, '+cols,()=>{
    const replies=[],t=new Terminal(cols,{send:b=>replies.push(...b)})
    const s=t.screen, before=s.ram.slice(), scale=cols/40
    const input=Uint8Array.from([255,163,147,164,5,254,...packet(image),255,164,1,254])
    for(let i=0;i<input.length;i++){
      assert.equal(t.consume(input.subarray(i,i+1)),1)
      if(i<input.length-6) assert.equal(s.mode,0)
    }
    assert.equal(t.state,'text')
    assert.deepEqual(replies,[4,1,128,2,cols,25])
    assert.equal(s.mode,3)
    const out=new Uint32Array(320*200*scale)
    s.paint(out,true)
    const original=new Uint32Array(renderMuc(image).buffer)
    for (let y=0;y<184;y++)for(let x=0;x<280;x++)for(let k=0;k<scale;k++)
      assert.equal(out[((8+y)*320+20+x)*scale+k],original[y*280+x])
    assert.equal(out[0],0xff000000)
    assert.deepEqual(s.ram,before)
    for(const mode of [0x90,0x91,0x92,0xb3]){
      t.consume(Uint8Array.from([...packet(image,2),255,mode,0,0,...([0x90,0x92].includes(mode)?[0]:[]),254]))
      assert.equal(s.mucScreen,null)
      assert.notEqual(s.mode,3)
    }
  })
}
test('malformed length, colour, view and version are drained, leaving the next command in sync',()=>{
  const errors=[],tx=[],t=new Terminal(40,{send:b=>tx.push(...b),notice:m=>errors.push(m)})
  const invalid=image.slice()
  invalid[0]=16
  const frames=[packet(new Uint8Array()),packet([255,163,254]),packet(invalid),packet(image,4),packet(image,1,2)]
  for(const frame of frames)t.consume(Uint8Array.from([...frame,255,163,0x92,254]))
  assert.equal(errors.length,5)
  assert.deepEqual(tx,[3,3,3,3,3])
  assert.equal(t.screen.mode,0)
})
