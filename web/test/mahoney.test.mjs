import test from 'node:test'
import assert from 'node:assert/strict'
import {Terminal,id} from '../ui/protocol.mjs'
import {Player} from '../ui/audio.mjs'
import {decodeMahoney, RECORD_SIZE, decodeFast, FAST, Resampler} from '../ui/mahoney.mjs'

const cmd=(...args)=>[0xff,...args,0xfe]
const fast=[0xff,0x87,1]
const high=[0xff,0x88,2]
const block=new Uint8Array(768).fill(0x37)
block.set([0,254,255,0x9f,0x37,0x0f,0x01])
block[766]=0x57
const eof=block.slice()
eof[767]=0xff
function client(cols=40) {
  const tx=[], audio={
    ahead:0, records:[], stops:0, ends:0,
    begin(){}, stream(pcm,hz){ this.records.push({pcm,hz}) },
    stop(){ this.stops++; this.ahead=0 }, end(){ this.ends++ }
  }
  const term=new Terminal(cols,{send:bytes=>tx.push(...bytes),audio})
  function feed(input, step=65536) {
    const bytes=Uint8Array.from(input)
    for (let i=0;i<bytes.length;i+=step) {
      const part=bytes.subarray(i,i+step)
      assert.equal(term.consume(part),part.length)
    }
  }
  return {term,tx,audio,feed}
}

test('SID04 and SID03 queries are distinct from the native PCM descriptor',()=>{
  const {feed,tx}=client()
  feed([...cmd(0xa2),...cmd(0xa4,6),...cmd(0xa3,0x87),...cmd(0xa3,0x88)],1)
  assert.deepEqual(tx,[...id,2,0,17,1,1])
})
test('8580 inverse curve has a true zero and 88 distinct levels',()=>{
  const codes=Uint8Array.from({length:RECORD_SIZE},(_,i)=>i&255)
  const pcm=decodeMahoney(codes)
  assert.equal(pcm[0x37],0)
  assert.equal(pcm[0x9f],-127.5/128)
  assert.equal(pcm[0x0f],126.5/128)
  assert.equal(pcm[0x01],42/128)
  assert.equal(new Set(pcm).size,88)
  assert.ok(pcm.every(x=>Number.isFinite(x) && Math.abs(x)<1))
})
for (const cols of [40,80]) {
  test(cols+' cols, SID04 selection, PAL timing, repeat with SID03 and return to text',()=>{
    for (const step of [1,2,57,767,768,1280,65536]) {
      const {term,feed,tx,audio}=client(cols)
      feed([...cmd(0xa3,0x87),...cmd(0xa3,0x88),...high,...block,...eof,254,
            ...fast,...eof,254,...cmd(0xa3,0x82)],step)
      assert.deepEqual(tx,[1,1,45,1,0,62,0,2])
      assert.deepEqual(audio.records.map(r=>r.hz),[21894,21894,15891])
      assert.deepEqual(audio.records[1].pcm,audio.records[2].pcm)
      assert.equal(audio.ends,2)
      assert.equal(term.state,'text')
      assert.equal(term.stream,null)
    }
  })
  test(cols+' cols, fragmented Mahoney records, embedded command bytes, repeated play and suffix',()=>{
    for (const step of [1,2,57,767,768,1280,65536]) {
      const {term,feed,tx,audio}=client(cols)
      feed([...fast,...block,...eof,254,...cmd(0xa3,0x82),255,0x87,0,...eof,254],step)
      assert.deepEqual(tx,[62,1,0,2,89,0])
      assert.deepEqual(audio.records.map(r=>r.hz),[15891,15891,11070])
      assert.equal(audio.records[0].pcm.length,768)
      assert.equal(audio.records[0].pcm[767],0)
      assert.equal(audio.records[1].pcm[767],1/128)
      assert.equal(audio.ends,2)
      assert.equal(term.state,'text')
      assert.equal(term.stream,null)
    }
  })
}
test('Space cancels once, suppresses new credits and drains outstanding records',()=>{
  const {term,feed,tx,audio}=client()
  feed([...fast,...block,...block.slice(0,200)])
  term.stopAudio()
  term.stopAudio()
  feed([...block.slice(200),...block,...eof,254,...cmd(0xa2)],19)
  assert.deepEqual(tx,[62,1,255,0,...id])
  assert.equal(audio.stops,1)
  assert.equal(audio.records.length,1)
  assert.equal(term.state,'text')
})
test('credits wait for playback, EOF waits for drain even without another packet',()=>{
  const {term,tx,feed,audio}=client()
  feed(fast)
  audio.ahead=0.25
  assert.equal(term.consume(block),0)
  assert.deepEqual(tx,[62])
  audio.ahead=0.12
  feed([...block,...eof])
  assert.deepEqual(tx,[62,1])
  assert.equal(term.state,'drain')
  audio.ahead=0
  term.pollAudio()
  term.pollAudio()
  assert.deepEqual(tx,[62,1,0])
  feed([254,...cmd(0xa3,0x87)])
  assert.deepEqual(tx,[62,1,0,1])
})
test('Space during final playback releases the pending suffix without a late FF',()=>{
  const {term,tx,feed,audio}=client()
  feed(fast)
  audio.ahead=0.14
  const end=Uint8Array.from([...eof,254,...cmd(0xa3,0x82)])
  assert.equal(term.consume(end),768)
  term.stopAudio()
  assert.equal(term.consume(end,768),end.length)
  assert.deepEqual(tx,[62,0,2])
  assert.equal(term.state,'text')
})
test('unavailable audio output still paces live TCP data',()=>{
  const player=new Player()
  for(let i=0;i<5;i++) player.stream(decodeMahoney(block),15891)
  assert.ok(player.ahead>0.15 && player.ahead<0.25)
  player.stop()
  assert.ok(player.ahead<=0)
})

test('SID04 stops once and discards a full eight-record window without granting extra credits',()=>{
  const {term,feed,tx,audio}=client()
  feed([...high,...block,...block.slice(0,200)])
  term.stopAudio()
  term.stopAudio()
  feed([...block.slice(200),...Array(7).fill([...block]).flat(),...eof,254,...cmd(0xa3,0x88)],41)
  assert.deepEqual(tx,[45,1,255,0,1])
  assert.equal(audio.records.length,1)
  assert.equal(audio.stops,1)
  assert.equal(term.state,'text')
})

test('SID04 output schedules 768 samples at 21894 Hz and waits for playback before EOF',()=>{
  const {term,feed,tx,audio}=client()
  feed(high)
  audio.ahead=0.25
  assert.equal(term.consume(block),0)
  audio.ahead=0.11
  feed([...block,...eof])
  assert.equal(term.state,'drain')
  assert.deepEqual(tx,[45,1])
  assert.equal(audio.records[0].pcm.length,768)
  assert.equal(audio.records[0].hz,21894)
  audio.ahead=0
  term.pollAudio()
  assert.deepEqual(tx,[45,1,0])
  feed([254])
  assert.equal(term.state,'text')
})

// $89: 512 samples, one byte of each half in turn
const samples=Uint8Array.from({length:512},(_,i)=>(i*7+3)%240)
const interleave=s=>Uint8Array.from({length:512},(_,i)=>s[(i>>1)+(i&1)*256])
const fastBlock=interleave(samples)
const fastEnd=fastBlock.slice()
fastEnd[511]=0xf0
test('the records of $89 come back in order, at 8 bits',()=>{
  const pcm=decodeFast(fastBlock)
  assert.deepEqual([...pcm],[...samples].map(v=>(v-128)/128))
  const last=decodeFast(fastEnd)
  assert.equal(last[510],pcm[510])
  assert.equal(last[511],last[510])
})
test('$89 pays every fourth record, tells when the sound stops and waits for its end',()=>{
  for (const step of [1,511,512,1460,65536]) {
    const {term,feed,tx,audio}=client(80)
    audio.gaps=7
    feed([...cmd(0xa3,0x89),0xff,0x89,0],step)
    assert.deepEqual(tx,[1,0x62])
    audio.gaps=8                          // the start
    feed(Array(4).fill([...fastBlock]).flat(),step)
    feed(Array(7).fill([...fastBlock]).flat(),step)
    assert.deepEqual(tx,[1,0x62,119,129])
    audio.gaps=9                          // the network was late
    feed(fastBlock,step)
    audio.ahead=0.3
    feed([...fastBlock,...fastEnd],step)
    assert.deepEqual(tx,[1,0x62,119,129,119])
    assert.equal(term.state,'drain')
    audio.ahead=0
    term.pollAudio()
    feed([254,...cmd(0xa3,0x82)],step)
    assert.deepEqual(tx,[1,0x62,119,129,119,0,2])
    assert.equal(audio.records.length,14)
    assert.ok(audio.records.every(r=>r.hz===32000 && r.pcm.length===512))
    assert.equal(term.state,'text')
  }
})
test('$89 waits when it has half a second ready, and stops at once',()=>{
  const {term,feed,tx,audio}=client()
  feed([0xff,0x89,0])
  audio.ahead=0.6
  assert.equal(term.consume(fastBlock),0)
  audio.ahead=0.4
  feed([...fastBlock,...fastBlock.slice(0,100)])
  term.stopAudio()
  term.stopAudio()
  feed([...fastBlock.slice(100),...Array(22).fill([...fastBlock]).flat(),...fastEnd,254,...cmd(0xa3,0x82)],777)
  assert.deepEqual(tx,[0x62,255,0,2])
  assert.equal(audio.records.length,1)
  assert.equal(audio.stops,1)
  assert.equal(term.state,'text')
})
test('the rate of the sound card: same tone, same level, no mark between records',()=>{
  for (const [from,to] of [[32000,48000],[32000,44100],[15891,48000],[21894,44100]]) {
    for (const hz of [0,440,5000]) {
      const tone=Float32Array.from({length:20*512},(_,i)=>hz ? Math.sin(2*Math.PI*hz*i/from) : 1)
      const pieces=size=>{
        const r=new Resampler(from,to), out=[]
        for (let i=0;i<tone.length;i+=size) out.push(...r.push(tone.subarray(i,i+size)))
        return out
      }
      const out=pieces(512), other=pieces(77)
      assert.ok(Math.abs(out.length-other.length)<2)
      assert.ok(other.every((v,i)=>i>=out.length || Math.abs(v-out[i])<1e-6))
      assert.ok(Math.abs(out.length-tone.length*to/from)<20*to/from)
      for (let i=200;i<out.length-200;i++) {
        // the first output is 15 samples ahead of the first input, 16 zeroes before it
        const ideal=hz ? Math.sin(2*Math.PI*hz*(i*from/to-1)/from) : 1
        assert.ok(Math.abs(out[i]-ideal)<0.002,`${from} ${to} ${hz} ${i} ${out[i]} ${ideal}`)
      }
    }
  }
})
