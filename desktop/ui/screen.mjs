import {fonts} from './font.mjs'
import {WIDTH as MUC_W, HEIGHT as MUC_H} from './mucsufli.mjs'

export const colors = [
  '#000000','#ffffff','#a34141','#83d9d4','#b657b8','#68b64e','#3831a2','#e1e665',
  '#b16939','#704a16','#e97976','#484848','#777777','#a2ef8c','#7976df','#afafaf'
]
const rgba = colors.map(c => 0xff000000 | parseInt(c.slice(5),16)<<16 |
  parseInt(c.slice(3,5),16)<<8 | parseInt(c.slice(1,3),16))
const inkCodes = [144,5,28,159,156,30,31,158,129,149,150,151,152,153,154,155]
export const word = (p, i=0) => p[i] | p[i+1]<<8

export class Screen {
  constructor(cols) {
    this.cols = cols
    this.ram = new Uint8Array(65536)
    this.matrix = this.ram.subarray(0x400, 0x400+1000)
    this.color = this.ram.subarray(0xd800, 0xd800+1000)
    this.bitmap = this.ram.subarray(0x2000, 0x2000+8000)
    this.chars = cols === 40 ? this.matrix : new Uint8Array(2000)
    this.inks = cols === 40 ? this.color : new Uint8Array(2000)
    this.mucScreen = null
    this.pens = [0,1,2,3]
    this.bg = this.border = this.topBg = this.mode = this.split = 0
    this.cursor = this.mixed = true
    this.reverse = false
    this.ink = 5
    this.window(0,24)
    this.clear()
  }
  window(top, bottom) {
    this.top = Math.min(this.cols===40 ? 23 : 24, top>127 ? 0 : top)
    this.bottom = Math.max(this.top, Math.min(24, bottom>127 ? 0 : bottom))
    this.at(0,0)
  }
  at(x,y) {
    this.x = Math.min(this.cols-1,x)
    this.y = Math.min(this.bottom,this.top+y)
  }
  fill(y, code) {
    const start = Math.min(y,24)*this.cols
    this.chars.fill(code, start, start+this.cols)
    this.inks.fill(this.ink, start, start+this.cols)
  }
  clear() {
    for(let i=this.top;i<=this.bottom;i++) this.fill(i,32)
    this.at(0,0)
  }
  scroll(n) {
    if (!n) return
    const a = this.top*this.cols, b = (this.bottom+1)*this.cols
    const size = Math.min(b-a, Math.abs(n)*this.cols)
    for (const cells of [this.chars,this.inks]) {
      const blank = cells === this.chars ? 32 : this.ink
      if (n>0) cells.copyWithin(a,a+size,b).fill(blank,b-size,b)
      else cells.copyWithin(a+size,a,b-size).fill(blank,a,a+size)
    }
  }
  down() {
    if (this.y === this.bottom) this.scroll(1)
    else this.y++
  }
  right() {
    if (++this.x === this.cols) { this.x=0; this.down() }
  }
  left() {
    if (this.x) this.x--
    else if (this.y>this.top) { this.y--; this.x=this.cols-1 }
  }
  edit(insert) {
    if (!insert) {
      if (!this.x && this.y===this.top) return
      this.left()
    }
    const i=this.cols*this.y+this.x, end=(this.y+1)*this.cols-1
    if (insert && this.chars[end]!==32) return
    for (const cells of [this.chars,this.inks]) {
      if (insert) cells.copyWithin(i+1,i,end)
      else cells.copyWithin(i,i+1,end+1)
      cells[insert ? i : end] = cells===this.chars ? 32 : this.ink
    }
  }
  pet(c) {
    if ((c>=32 && c<128) || c>=160) {
      const code=c<96 ? c&63 : c<128 ? c&95 : c<192 ? c^192 : c^128
      const i=this.y*this.cols+this.x
      this.chars[i]=code | (this.reverse ? 128 : 0)
      this.inks[i]=this.ink
      this.right()
      return
    }
    switch(c) {
      case 13: case 141: this.x=0; this.reverse=false; this.down(); break
      case 14: case 142: this.mixed=c===14; break
      case 17: this.down(); break
      case 145: this.y=Math.max(this.top,this.y-1); break
      case 18: case 146: this.reverse=c===18; break
      case 19: this.at(0,0); break
      case 147: this.clear(); break
      case 20: case 148: this.edit(c===148); break
      case 29: this.right(); break
      case 157: this.left(); break
      default: {
        const color=inkCodes.indexOf(c)
        if (color>=0) this.ink=color
      }
    }
  }
  // The new image is independent of the C64 RAM model and the text page.
  showMuc(bytes) {
    const src=new Uint32Array(bytes.buffer,bytes.byteOffset,MUC_W*MUC_H)
    const scale=this.cols/40, stride=320*scale
    const frame=new Uint32Array(stride*200).fill(0xff000000)
    for (let y=0;y<MUC_H;y++) {
      let j=(y+(200-MUC_H)/2)*stride+(320-MUC_W)*scale/2
      for (let x=0;x<MUC_W;x++) {
        const color=src[y*MUC_W+x]
        frame[j++]=color
        if (scale===2) frame[j++]=color
      }
    }
    this.mucScreen=frame
    this.split=this.border=0
    this.mode=3
  }
  display(op,p) {
    if (op===0x90 || op===0x91 || op===0x92 || op===0xb3) this.mucScreen=null
    switch (op) {
      case 0x90: case 0x91: case 0x92:
        this.mode=op-0x90
        this.border=p[1]&15
        if (p.length>2) this.bg=this.topBg=p[2]&15
        if (!this.mode) { this.split=0; this.mixed=true }
        break
      case 0xb0: this.at(...p); break
      case 0xb1: this.fill(...p); break
      case 0xb2: this.cursor=!!p[0]; break
      case 0xb3: {
        const row=p[0]&31
        this.split=row<=24 ? row : 0
        if (this.split) {
          this.mode=p[0]&128 ? 2 : 1
          this.topBg=p[1]&15
          this.bg=p[1]>>4
          this.top=this.y=row
          this.bottom=Math.max(this.bottom,row)
          this.x=0
        } else { this.mode=0; this.top=0 }
        break
      }
      case 0xb5: this.window(...p); break
      case 0xb6: this.scroll((p[0]<<24)>>24); break
      case 0xb7: this.ink=p[0]&15; break
      default: this.draw(op,p)
    }
  }
  // Multicolor pixels are two dot clocks wide. Each 8x8 cell has a
  // shared color pair at $0400 and a third color at $D800.
  get w() { return this.mode===2 ? 160 : 320 }
  get h() { return (this.split || 25)*8 }
  point(x,y,pen) {
    const multi=this.mode===2, bits=multi ? 2 : 1
    const cell=(y>>3)*40+((x*bits)>>3)
    const i=cell*8+(y&7), shift=8-bits-((x*bits)&7), mask=multi?3:1
    if (pen===undefined) return (this.bitmap[i]>>shift)&mask
    this.bitmap[i]=(this.bitmap[i]&~(mask<<shift)) | (pen<<shift)
    const color=this.pens[pen]
    if (pen===1) this.matrix[cell]=(this.matrix[cell]&15)|(color<<4)
    else if (pen===3) this.color[cell]=color
    else if (!multi || pen===2) this.matrix[cell]=(this.matrix[cell]&240)|color
  }
  flood(x,y,pen) {
    const before=this.point(x,y)
    if (before===pen) return
    const w=this.w, h=this.h, stack=new Uint16Array(w*h)
    let size=0
    const visit=(a,b)=>{
      if (this.point(a,b)===before) {
        this.point(a,b,pen)
        stack[size++]=b*w+a
      }
    }
    visit(x,y)
    while(size) {
      const i=stack[--size], a=i%w, b=Math.floor(i/w)
      if (a) visit(a-1,b)
      if (b) visit(a,b-1)
      if (a+1<w) visit(a+1,b)
      if (b+1<h) visit(a,b+1)
    }
  }
  draw(op,p) {
    if (this.mucScreen) return
    const pen=p[0], multi=this.mode===2
    if (op===0x98) {
      this.bitmap.fill(0)
      this.matrix.fill(this.pens[1]<<4 | this.pens[multi?2:0],0,this.h*5)
      this.color.fill(this.pens[3],0,this.h*5)
      return
    }
    if (op===0x99) {
      if (pen<4) this.pens[pen]=p[1]&15
      if (pen===0) this.topBg=p[1]&15
      return
    }
    if (!this.mode || pen>(multi?3:1)) return
    let x=word(p,1), y=word(p,3), u=word(p,5), v=word(p,7)
    const w=this.w, h=this.h
    if (x>=w || y>=h) return
    const dot=(a,b)=>{ if (a>=0 && b>=0 && a<w && b<h) this.point(a,b,pen) }
    if (op===0x9a) dot(x,y)
    if (op===0x9e) this.flood(x,y,pen)
    if (op===0x9d) {
      if (u>w || v>h) return
      const steps=Math.max(1,Math.ceil(2*Math.PI*Math.max(u,v)*2))
      for (let i=0;i<steps;i++) {
        const t=2*Math.PI*i/steps
        dot(x+Math.round(u*Math.cos(t)),y+Math.round(v*Math.sin(t)))
      }
    }
    if (u>=w || v>=h) return
    if (op===0x9b) {
      const dx=Math.abs(u-x), dy=-Math.abs(v-y), sx=x<u?1:-1, sy=y<v?1:-1
      let err=dx+dy
      for (;;) {
        dot(x,y)
        if (x===u && y===v) break
        const e=2*err
        if (e>=dy) { err+=dy; x+=sx }
        if (e<=dx) { err+=dx; y+=sy }
      }
    }
    if (op===0x9c) {
      for(let j=Math.min(y,v);j<=Math.max(y,v);j++)
        for(let i=Math.min(x,u);i<=Math.max(x,u);i++)
          if (p[9] || j===y || j===v || i===x || i===u) dot(i,j)
    }
  }
  // The target is a 320x200 or 640x200 ImageData viewed as Uint32 pixels.
  paint(target, blink) {
    if (this.mucScreen) { target.set(this.mucScreen); return }
    const scale=this.cols/40, font=fonts[+this.mixed]
    let out=0
    for(let y=0;y<200;y++) {
      if (this.mode && y<this.h) {
        const step=this.mode===2 ? 2 : 1
        for(let i=0;i<40;i++) {
          const cell=(y>>3)*40+i, b=this.bitmap[cell*8+(y&7)], ab=this.matrix[cell]
          for(let shift=8-step;shift>=0;shift-=step) {
            const pen=(b>>shift)&(step===2 ? 3 : 1)
            const c=pen===1 ? ab>>4 : pen===3 ? this.color[cell]&15 :
              (!pen && step===2) ? this.topBg : ab&15
            for(let k=0;k<scale*step;k++) target[out++]=rgba[c]
          }
        }
      } else {
        for(let x=0;x<this.cols;x++) {
          const cell=(y>>3)*this.cols+x, c=this.chars[cell]
          const inv=(c>>7) ^ (this.cursor && blink && this.x===x && this.y===(y>>3) ? 1 : 0)
          const line=font[(c&127)*8+(y&7)] ^ (inv ? 255 : 0)
          const ink=rgba[this.inks[cell]&15], bg=rgba[this.bg]
          for(let mask=128;mask;mask>>=1) target[out++]=line&mask ? ink : bg
        }
      }
    }
  }
}
