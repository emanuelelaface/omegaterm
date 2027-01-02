// Streamed audio of OmegaTerm: $87, $88 and $89.
// $87 and $88 carry SID settings for the 8580 transfer curve of RetroBBS.
// The SID register is nonlinear. Each entry is the midpoint of the
// input interval for that code, relative to unsigned PCM silence (128).
// Omitted codes decode to silence. No chip ROM or cartridge is needed.
export const RECORD_SIZE=768
const levels=new Float32Array(256)
const midpoints={
  0x01:42, 0x02:47.5, 0x03:53.5, 0x04:59.5, 0x05:66, 0x06:71.5, 0x07:77.5,
  0x08:85, 0x09:91, 0x0a:96.5, 0x0b:102, 0x0c:109, 0x0d:114.5, 0x0e:120.5,
  0x0f:126.5, 0x11:31, 0x12:26, 0x13:20, 0x14:15, 0x15:9.5, 0x16:4,
  0x17:-1.5, 0x18:-7.5, 0x28:83, 0x29:89, 0x2c:107, 0x2d:113, 0x2e:119,
  0x2f:125, 0x37:0, 0x39:-12, 0x3a:-17.5, 0x3b:-22.5, 0x3c:-27.5, 0x3d:-32.5,
  0x3e:-37.5, 0x3f:-45.5, 0x41:45, 0x42:50, 0x43:56.5, 0x44:63, 0x45:68.5,
  0x46:74.5, 0x47:81, 0x48:87.5, 0x49:93.5, 0x4a:99.5, 0x4b:105, 0x4c:111.5,
  0x4d:117, 0x4e:123, 0x51:33.5, 0x52:28.5, 0x53:23, 0x54:17.5, 0x55:12,
  0x56:7, 0x57:1, 0x58:-5, 0x77:2, 0x78:-3, 0x79:-9.5, 0x7a:-15,
  0x7b:-20, 0x7c:-25, 0x7d:-30, 0x7e:-35, 0x80:38.5, 0x90:36, 0x97:-42,
  0x98:-56, 0x99:-66.5, 0x9a:-77, 0x9b:-87.5, 0x9c:-98, 0x9d:-108.5, 0x9e:-119,
  0x9f:-127.5, 0xd7:-39.5, 0xd8:-50.5, 0xd9:-61, 0xda:-72, 0xdb:-82, 0xdc:-93,
  0xdd:-103, 0xde:-114, 0xdf:-124, 0xf0:35
}
for (const [code,level] of Object.entries(midpoints)) levels[code]=level/128

export function decodeMahoney(record) {
  const pcm=new Float32Array(RECORD_SIZE)
  for (let i=0;i<RECORD_SIZE;i++) pcm[i]=levels[record[i]]
  // Only the very last byte is reserved. The C64 repeats its neighbour.
  if (record[RECORD_SIZE-1]===255) pcm[RECORD_SIZE-1]=pcm[RECORD_SIZE-2]
  return pcm
}

// $89. The C64 gets SID settings here too, but this terminal asks for plain
// 8-bit samples: it has no need to go through the curve and back. Byte 2n is
// sample n and byte 2n+1 is sample 256+n, the order that suits the C64.
export const FAST={record:512, rate:32000, answer:0x62, credit:4, empty:119}
export function decodeFast(record) {
  const half=FAST.record/2, pcm=new Float32Array(FAST.record)
  for (let i=0;i<half;i++) {
    pcm[i]=(record[2*i]-128)/128
    pcm[half+i]=(record[2*i+1]-128)/128
  }
  if (isLast(record)) pcm[FAST.record-1]=pcm[FAST.record-2]
  return pcm
}
export const isLast=record=>record[FAST.record-1]>=0xf0

// From the rate of the stream to the one of the sound card. A browser does it
// for each buffer on its own, and leaves a mark at every border.
const TAPS=32, PHASES=128
export class Resampler {
  constructor(from,to) {
    this.from=from
    this.step=from/to
    const cut=Math.min(1,to/from)/2
    // One row of weights for each position between two input samples
    this.rows=Array.from({length:PHASES+1},(_,p)=>{
      const row=Float32Array.from({length:TAPS},(_,k)=>{
        const x=k+1-TAPS/2-p/PHASES
        return (x ? Math.sin(2*Math.PI*cut*x)/(Math.PI*x) : 2*cut)*Math.cos(Math.PI*x/TAPS)**2
      })
      const sum=row.reduce((a,b)=>a+b)
      return row.map(v=>v/sum)
    })
    this.input=new Float32Array(TAPS/2)
    this.at=0
  }
  push(samples) {
    const input=new Float32Array(this.input.length+samples.length)
    input.set(this.input)
    input.set(samples,this.input.length)
    const out=[]
    let at=this.at
    for (;at+TAPS<=input.length;at+=this.step) {
      const i=Math.floor(at), f=(at-i)*PHASES, p=Math.floor(f), b=f-p
      const low=this.rows[p], high=this.rows[p+1]
      let v=0
      for (let k=0;k<TAPS;k++) v+=input[i+k]*(low[k]+(high[k]-low[k])*b)
      out.push(v)
    }
    this.input=input.slice(Math.floor(at))
    this.at=at-Math.floor(at)
    return Float32Array.from(out)
  }
}
