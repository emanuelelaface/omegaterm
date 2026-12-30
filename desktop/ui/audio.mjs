// Lightweight PAL SID-style synthesizer for Turbo56K register streams.
// It approximates the analog filter, oscillator combinations and envelopes.
const attack=[2,8,16,24,38,56,68,80,100,250,500,800,1000,3000,5000,8000]
const release=[6,24,48,72,114,168,204,240,300,750,1500,2400,3000,9000,15000,24000]
const rate=44100
export class Synth {
  constructor() {
    this.reg=new Uint8Array(25)
    this.voices=[0,1,2].map(()=>({phase:0,amp:0,gate:0,noise:0,seed:0x7ffff8}))
    this.low=this.band=0
  }
  render(flags,writes) {
    const r=this.reg
    this.voices.forEach((v,i)=>{
      if (flags & (1<<(29+i))) { r[i*7+4]=0; v.gate=0 }
      if (flags & (1<<(26+i))) { r[i*7+5]=r[i*7+6]=0; v.amp=0 }
    })
    for (const [k,value] of writes) r[k]=value
    this.voices.forEach((v,i)=>{
      const b=i*7
      v.freq=(r[b]+r[b+1]*256)*985248/(16777216*rate)
      v.pw=(r[b+2]+(r[b+3]&15)*256)/4096
      v.ctrl=r[b+4]
      if (!v.gate && (v.ctrl&1)) v.up=true
      v.gate=v.ctrl&1
      v.rise=1000/(rate*attack[r[b+5]>>4])
      v.sustain=(r[b+6]>>4)/15
      v.fall=1-Math.exp(-5000/(rate*(v.gate ? release[r[b+5]&15] : release[r[b+6]&15])))
    })
    const samples=new Float32Array(rate/50)
    const cut=2*Math.sin(Math.PI*(30+(r[22]*8+(r[21]&7))*5)/rate)
    const damping=1.4-(r[23]>>4)*0.07
    for (let j=0;j<samples.length;j++) {
      let raw=0, filtered=0
      for (let i=0;i<3;i++) {
        const v=this.voices[i], mod=this.voices[(i+2)%3], c=v.ctrl
        if (!v.gate) v.amp-=v.amp*v.fall
        else if (v.up) {
          v.amp=Math.min(1,v.amp+v.rise)
          if (v.amp===1) v.up=false
        } else if (v.amp>v.sustain) v.amp+=(v.sustain-v.amp)*v.fall
        const old=v.phase
        v.phase=(c&8 || (c&2 && mod.wrap)) ? 0 : (v.phase+v.freq)%1
        v.wrap=old>v.phase
        if ((old*16|0)!==(v.phase*16|0)) {
          v.seed=((v.seed<<1) | (((v.seed>>22)^(v.seed>>17))&1))&0x7fffff
          v.noise=(v.seed&255)/127.5-1
        }
        let wave=1
        if (!(c&240) || c&8) wave=0
        if (c&16) wave*=(1-4*Math.abs(v.phase-0.5))*(c&4 && mod.phase>=0.5 ? -1 : 1)
        if (c&32) wave*=2*v.phase-1
        if (c&64) wave*=v.phase<v.pw ? 1 : -1
        if (c&128) wave*=v.noise
        if (r[23]&(1<<i)) filtered+=wave*v.amp
        else if (!(i===2 && r[24]&128)) raw+=wave*v.amp
      }
      // Two half-steps keep the filter stable at high cutoff settings.
      let high
      for (let k=0;k<2;k++) {
        this.low+=cut*0.5*this.band
        high=filtered-this.low-damping*this.band
        this.band+=cut*0.5*high
      }
      if (r[24]&16) raw+=this.low
      if (r[24]&32) raw+=this.band
      if (r[24]&64) raw+=high
      samples[j]=Math.tanh(raw*0.45)*(r[24]&15)/15
    }
    return samples
  }
}
export class Player {
  constructor() {
    this.sources=new Set()
    this.until=0
    this.silentUntil=0
    this.samples=[]
  }
  init(enabled) {
    this.enabled=enabled
    try {
      if (!this.ctx) {
        this.ctx=new AudioContext()
        this.gain=this.ctx.createGain()
        this.gain.connect(this.ctx.destination)
      }
      this.gain.gain.value=enabled ? 0.55 : 0
      this.ctx.resume().catch(()=>{})
    } catch { this.ctx=null }
  }
  get ahead() {
    return Math.max(0,this.ctx?.state==='running' ? this.until-this.ctx.currentTime :
      this.silentUntil-performance.now()/1000)
  }
  play(data,hz) {
    const ctx=this.ctx
    if (!ctx || ctx.state!=='running') return
    const src=ctx.createBufferSource()
    src.buffer=ctx.createBuffer(1,data.length,hz)
    src.buffer.copyToChannel(data,0)
    src.connect(this.gain)
    this.sources.add(src)
    src.onended=()=>this.sources.delete(src)
    if (this.until<=ctx.currentTime) this.until=ctx.currentTime+0.07
    src.start(this.until)
    this.until+=data.length/hz
  }
  begin() { this.synth=new Synth() }
  mahoney(samples,hz) {
    if (this.ctx?.state==='running') this.play(samples,hz)
    else {
      // Keep TCP credits paced even if the device or AudioContext is unavailable.
      this.silentUntil=Math.max(this.silentUntil,performance.now()/1000)+samples.length/hz
    }
  }
  pcm(b) {
    this.samples.push(((b&15)-7.5)/9,((b>>4)-7.5)/9)
    if (this.samples.length>=512) this.end()
  }
  end() {
    if (this.samples.length) this.play(Float32Array.from(this.samples),11050)
    this.samples=[]
  }
  frame(flags,writes) { this.play(this.synth.render(flags,writes),rate) }
  bell() {
    if (this.enabled && this.ahead<=0) this.play(Float32Array.from({length:3000},(_,i)=>
      Math.sin(i*2*Math.PI*880/rate)*0.3*(1-i/3000)),rate)
  }
  stop() {
    for (const source of this.sources) source.stop()
    this.sources.clear()
    this.samples=[]
    this.until=0
    this.silentUntil=0
  }
}
