import {binary} from './residfp-wasm.mjs'
import {Resampler} from './mahoney.mjs'

const rate=44100
let compiled
// The WASI C runtime references file descriptors. No filesystem or device
// access is needed for synthesis. Report BADF for every such request.
const badFd=()=>8
const imports={wasi_snapshot_preview1:{fd_close:badFd,fd_seek:badFd,fd_write:badFd}}

export class Synth {
  constructor() {
    compiled ??= new WebAssembly.Module(Uint8Array.from(atob(binary),c=>c.charCodeAt(0)))
    this.chip=new WebAssembly.Instance(compiled,imports).exports
    this.chip._initialize()
    this.reset()
  }
  reset() { this.chip.sid_start() }
  render(flags,writes) {
    const chip=this.chip
    // Same hard-restart bit order as the C64 player. The chip advances
    // between writes so that a gate retrigger is actually observed.
    for (let i=2;i>=0;i--)
      if (flags & (1<<(29+i))) chip.sid_write(i*7+4,0)
    for (let i=2;i>=0;i--) {
      if (flags & (1<<(26+i))) {
        chip.sid_write(i*7+5,0)
        chip.sid_write(i*7+6,0)
      }
    }
    for (const [reg,value] of writes) chip.sid_write(reg,value)
    const ptr=chip.sid_frame()
    const samples=new Int16Array(chip.memory.buffer,ptr,rate/50)
    return Float32Array.from(samples,v=>v/32768)
  }
}

export class Player {
  constructor() {
    this.sources=new Set()
    this.until=0
    this.silentUntil=0
    this.samples=[]
    this.gaps=0             // times the sound has started, also after a pause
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
    if (this.until<=ctx.currentTime) {
      this.until=ctx.currentTime+0.07
      this.gaps++
    }
    src.start(this.until)
    this.until+=data.length/hz
  }
  begin(kind) {
    this.resampler=null
    // Reuse the expensive model tables across tunes. Leave the PCM and
    // Mahoney paths independent of SID emulation.
    if (kind!=='sid') return
    if (this.synth) this.synth.reset()
    else this.synth=new Synth()
  }
  stream(samples,hz) {
    if (this.ctx?.state==='running') {
      if (this.resampler?.from!==hz) this.resampler=new Resampler(hz,this.ctx.sampleRate)
      this.play(this.resampler.push(samples),this.ctx.sampleRate)
    } else {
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
