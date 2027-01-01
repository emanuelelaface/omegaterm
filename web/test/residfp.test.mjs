import test from 'node:test'
import assert from 'node:assert/strict'
import {Player} from '../ui/audio.mjs'
import {Terminal} from '../ui/protocol.mjs'

test('Differential SID streams start at full volume, respect explicit mute and reset between tunes',()=>{
  const audio=new Player(), levels=[]
  const term=new Terminal(40,{audio,send:()=>{}})
  const send=bytes=>{for(const b of bytes) term.consume(Uint8Array.of(b))}
  const start=[255,132,7,0,0,0,0x52,32,33,240,255]
  const hold=[4,0,0,0,0,255]
  const mute=[5,1,0,0,0,0,255]
  audio.play=(samples,rate)=>{
    assert.equal(rate,44100)
    assert.equal(samples.length,882)
    // A constant DC bias from the modeled filter is inaudible.
    const mean=samples.reduce((sum,v)=>sum+v,0)/samples.length
    levels.push(Math.sqrt(samples.reduce((sum,v)=>sum+(v-mean)**2,0)/samples.length))
  }
  audio.begin('pcm')
  audio.begin('mahoney')
  assert.equal(audio.synth,undefined)
  for(let tune=0;tune<2;tune++) {
    send(start)
    send(hold)
    assert.ok(levels.at(-1)>0.01)
    send(mute)
    for(let i=0;i<20;i++) send(hold)
    assert.ok(levels.at(-1)<0.001)
    send([0])
    assert.equal(term.state,'text')
  }
  assert.equal(levels.length,46)
})
