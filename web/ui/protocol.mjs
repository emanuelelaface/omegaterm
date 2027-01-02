import {Screen, word} from './screen.mjs'
import {RECORD_SIZE,decodeMahoney,FAST,decodeFast,isLast} from './mahoney.mjs'
import {SIZE as MUC_SIZE, renderMuc} from './mucsufli.mjs'

// Parameter counts double as the $A3 feature table. Unassigned commands
// are unsupported. $A1 consumes legacy speech text until screen selection.
const parameters = new Map()
for (const [first, row] of [
  [0x80,[2,1,2,0,0,25,0,1,1,1]], [0x90,[3,2,3,4]], [0x98,[0,2,5,9,10,9,5]],
  [0xa0,[0,0,0,1,1]], [0xb0,[2,2,1,2,0,2,1,1]]
]) row.forEach((v,i)=>parameters.set(first+i,v))

// Both editions use the same 22-byte terminal ID followed by the Turbo56K version.
export const id = [...new TextEncoder().encode('RTOMEGATERM 1.0 UCI'.padEnd(22)),0,8]
const defaultOrder=()=>Uint8Array.from({length:25}, (_,i)=>i)
export function crc16(bytes) {
  let crc=65535
  for (const byte of bytes) {
    crc ^= byte<<8
    for (let bit=0;bit<8;bit++) crc=((crc<<1) ^ (crc&32768 ? 0x1021 : 0))&65535
  }
  return crc
}

export class Terminal {
  constructor(cols, io) {
    this.screen=new Screen(cols)
    this.io=io
    this.state='text'
    this.order=defaultOrder()
    this.pointer=0x801
    this.speech=false
    this.reply=[]
    this.stream=null
    this.program=null
    this.file=null
  }
  flush() {
    if (this.reply.length) this.io.send(Uint8Array.from(this.reply))
    this.reply.length=0
  }
  answer(...bytes) {
    this.reply.push(...bytes)
    if (this.reply.length>=4096) this.flush()
  }
  // Once a length is known the payload is opaque, including $00, $FE and $FF.
  read(size,done) {
    if (!size) return done(new Uint8Array())
    this.state='block'
    this.data=new Uint8Array(size)
    this.offset=0
    this.done=done
  }
  // Return the first unconsumed index. The UI can yield for a dialog,
  // playback pacing or a rendering deadline without losing a TCP suffix.
  consume(bytes, i=0, deadline=Infinity) {
    let count=0
    this.pollAudio()
    while (i<bytes.length && this.state!=='offer' && this.state!=='drain') {
      if ((count++ & 63)===0 && performance.now()>=deadline) break
      if (this.audioBlocked) break
      if (this.state==='block') {
        const n=Math.min(bytes.length-i,this.data.length-this.offset)
        this.data.set(bytes.subarray(i,i+n),this.offset)
        i+=n
        this.offset+=n
        if (this.offset===this.data.length) {
          this.state='command'
          this.done(this.data)
        }
        continue
      }
      const c=bytes[i++]
      if (this.state==='pcm') {
        if (!c) this.endStream()
        else if (!this.cancel) this.io.audio?.pcm(c)
      } else if (this.state==='sid') {
        if (!c) this.endStream()
        else if (c!==255) this.read(c, data=>this.frame(data))
      } else if (this.state==='filename') {
        if (!c) this.offer()
        else if (this.file.name.length<64) this.file.name+=String.fromCharCode(c&127)
      } else if (c===255) this.state='command'
      else if (c===254) this.state='text'
      else if (this.state==='command') {
        const size=parameters.get(c)
        if (size===undefined) this.state='text'
        else this.read(size,p=>this.command(c,p))
      } else if (!this.speech) {
        if (c===7) this.io.audio?.bell()
        else this.screen.pet(c)
      }
    }
    this.flush()
    return i
  }
  command(op,p) {
    const s=this.screen
    switch (op) {
      case 0x80: this.pointer=word(p); break
      case 0x81: this.pointer=({0:0x400,16:0x2000,32:0xd800})[p[0]] ?? 0x801; break
      case 0x82: this.read(word(p),block=>this.memory(block)); break
      case 0x83: case 0x84:
        this.state=this.stream=op===0x83 ? 'pcm' : 'sid'
        this.cancel=false
        this.frames=0
        this.io.audio?.begin(this.stream)
        break
      case 0x85: this.order=p.every(v=>v<25) ? p : defaultOrder(); break
      case 0x86: this.startFile(); break
      case 0x87: case 0x88: {
        // PAL 8580. Bit 7 clear selects the 8580 curve. The clock period
        // selects the exact sample rate used by the server's resampler.
        // $88 mode 2 uses 45 PAL cycles. Keep $87 mode semantics for
        // older servers, including the 89-cycle low-rate mode.
        const period=op===0x88 && p[0]===2 ? 45 : (p[0]&1) ? 62 : 89
        this.stream='mahoney'
        this.cancel=false
        this.mahoneyRate=Math.round(985248/period)
        this.io.audio?.begin(this.stream)
        this.answer(period)
        this.read(RECORD_SIZE,data=>this.mahoneyRecord(data))
        break
      }
      case 0x89:
        this.stream='pcm8'
        this.cancel=false
        this.records=0
        this.gaps=this.io.audio?.gaps
        this.io.audio?.begin(this.stream)
        this.answer(FAST.answer)
        this.read(FAST.record,data=>this.fastRecord(data))
        break
      // Private OmegaTerm experiment. $93 version, view, size lo/hi, data.
      // Consume even unsupported packets by their declared length.
      case 0x93:
        this.read(word(p,2),data=>{
          if (p[0]!==1 || p[1]>3 || data.length!==MUC_SIZE || data.subarray(0,14).some(c=>c>15)) {
            this.io.notice?.('Skipped invalid MUCSUFLI picture')
            return
          }
          s.showMuc(renderMuc(data,{phase:[-1,-1,0,1][p[1]],pal:p[1]===0}))
        })
        break
      case 0xa0: case 0xa1: this.speech=op===0xa1; this.state='text'; break
      case 0xa2: this.answer(...id); break
      case 0xa3: this.answer(p[0]===0xa1 ? 128 : parameters.get(p[0]) ?? 128); break
      case 0xa4: {
        const info=[[0],[s.cols,25],[0],[64,0],[0,0],[0x80],[0,17]][p[0]] || []
        this.answer(info.length,...info)
        break
      }
      case 0xb4: this.answer(s.x,s.y-s.top); this.state='text'; break
      default:
        s.display(op,p)
        if (op===0xb0 || op===0xb7) this.state='text'
    }
  }
  memory(block) {
    const a=this.pointer, end=a+block.length
    if (!block.length) return
    if ((a>=0x400 && end<=0xc000) || (a>=0xd800 && end<=0xdc00)) {
      this.screen.ram.set(block,a)
      if (a===0x801) {
        this.program=new Uint8Array(block.length+2)
        this.program.set([1,8])
        this.program.set(block,2)
      }
    } else this.io.notice?.('Skipped invalid memory block')
  }
  get audioBlocked() {
    if (!this.stream || this.cancel) return false
    const limit=this.state==='drain' ? 0 : ({mahoney:0.16,pcm8:0.5})[this.stream] ?? 1.3
    return (this.io.audio?.ahead ?? 0)>limit
  }
  mahoneyRecord(data) {
    if (!this.cancel) this.io.audio?.stream(decodeMahoney(data),this.mahoneyRate)
    if (data[RECORD_SIZE-1]===255) {
      this.state='drain'
      this.pollAudio()
    } else {
      // Only acknowledge complete records. After Space, discard all data
      // already in flight up to EOF without granting further credits.
      if (!this.cancel) this.answer(1)
      this.read(RECORD_SIZE,next=>this.mahoneyRecord(next))
    }
  }
  // Four records for each answer, which also says how the sound is going:
  // the server lowers the rate if it stops too often.
  fastRecord(data) {
    const audio=this.io.audio
    if (!this.cancel) audio?.stream(decodeFast(data),FAST.rate)
    if (isLast(data)) {
      this.state='drain'
      this.pollAudio()
      return
    }
    if (++this.records%FAST.credit===0 && !this.cancel) {
      const gaps=audio?.gaps
      this.answer(FAST.empty+(gaps===this.gaps ? 10 : 0))
      this.gaps=gaps
    }
    this.read(FAST.record,next=>this.fastRecord(next))
  }
  pollAudio() {
    if (this.state!=='drain' || this.audioBlocked) return
    this.endStream()
    this.answer(0)
    this.flush()
  }
  stopAudio() {
    if (!this.stream || this.cancel) return
    this.cancel=true
    this.io.audio?.stop()
    if (this.state==='drain') this.pollAudio()
    else if (this.stream!=='sid') { this.answer(255); this.flush() }
  }
  endStream() {
    this.io.audio?.end()
    this.state=this.stream==='sid' ? 'text' : 'command'
    this.stream=null
  }
  frame(data) {
    if (data.length>=4 && data.length<=29 && !this.cancel) {
      const flags=new DataView(data.buffer).getUint32(0)
      let n=4
      const writes=[]
      for (let k=0;k<25;k++) {
        if (flags & (1<<k)) writes.push([this.order[k],data[n++]])
      }
      if (n===data.length) this.io.audio?.frame(flags,writes)
      else this.io.notice?.('Skipped malformed SID frame')
    }
    if (++this.frames%100===50) this.answer(this.cancel ? 255 : 1)
    this.state='sid'
  }
  startFile() {
    this.read(1, type=>{
      this.file={name:'', ext:(type[0]&128) ? '.prg' : '.seq', chunks:[], size:0}
      this.state='filename'
    })
  }
  offer() {
    if (!this.file.name) { this.file=null; this.state='text'; return }
    this.file.name=this.file.name.replace(/[^a-zA-Z0-9 _.-]/g,'_').replace(/\.(prg|seq)$/i,'')+this.file.ext
    this.state='offer'
    this.io.offer(this.file.name)
  }
  accept(ok) {
    if (this.state!=='offer') return
    this.answer(ok ? 129 : 66)
    this.flush()
    if (ok) this.nextBlock()
    else { this.file=null; this.state='text' }
  }
  nextBlock() {
    this.read(4,header=>{
      const size=header[0]*256+header[1], crc=header[2]*256+header[3]
      const f=this.file
      if (!size) {
        if (!f.cancel && !f.retry) {
          const output=new Uint8Array(f.size)
          let offset=0
          for (const b of f.chunks) { output.set(b,offset); offset+=b.length }
          this.io.save(f.name,output)
        } else this.io.notice?.('Transfer canceled')
        this.file=null
        // Optional trailing padding consists of harmless PETSCII nulls.
        this.state='text'
        return
      }
      this.read(size,bytes=>{
        if (size>256 || f.size+size>16777216 || f.cancel || f.chunks.length>=65536) {
          this.answer(66)
          this.file=null
          this.state='text'
          this.io.notice?.('Transfer canceled')
          return
        }
        f.retry=crc16(bytes)!==crc
        if (!f.retry) { f.chunks.push(bytes); f.size+=size }
        this.answer(f.retry ? 170 : 129)
        this.nextBlock()
      })
    })
  }
}
