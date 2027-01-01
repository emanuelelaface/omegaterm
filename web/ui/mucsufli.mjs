// MIT · Experimental viewer for the four Algorithm / Algotech side 4 pictures.
// This is the on-disk layout without PRG load addresses. It is not a PRG player.
export const WIDTH = 280, HEIGHT = 184, SIZE = 14 + 170*HEIGHT

// Same palette as RetroBBS plugins/c64gfx.py, in VIC-II index order.
const rgb = '000000 ffffff 753d3d 7bb4b4 7d4488 5c985c 343383 cbcc7c 7c552f 523e00 a76f6f 4e4e4e 767676 9fdb9f 6d6cbc a3a3a3'
  .split(' ').map(s=>[0,2,4].map(k=>parseInt(s.slice(k,k+2),16)))
const luma = rgb.map(([r,g,b])=>.299*r+.587*g+.114*b)

export function decodeField(data, phase, underlay=true) {
  if (data.length !== SIZE || data.subarray(0,14).some(c=>c>15) || (phase!==0 && phase!==1))
    throw new RangeError('Invalid MUCSUFLI data or phase')
  const pixels=new Uint8Array(WIDTH*HEIGHT)
  const pal=phase*7
  // The slideshow fills scanlines from the middle outwards, 91,92,90,93,...
  for (let y=0;y<HEIGHT;y++) {
    const n=y<92 ? 2*(91-y) : 2*(y-92)+1
    const base=14+n*170, attr=base+35*phase
    const bits=attr+70, sprites=base+140+15*phase
    for (let x=0;x<WIDTH;x++) {
      const col=x>>3, pair=data[attr+col]
      let ink=pair&15
      // The five X-expanded multicolour sprites are behind the bitmap.
      // X starts at $40 or $42, the first data column at VIC X=$38.
      const sx=x-8-phase*2
      if (data[bits+col] & (128>>(x&7))) ink=pair>>4
      else if (underlay && sx>=0 && sx<240) {
        const val=(data[sprites+(sx>>4)]>>(6-2*((sx>>2)&3)))&3
        if (val) ink=data[pal+(val===1 ? 0 : val===3 ? 1 : 2+Math.floor(sx/48))]
      }
      pixels[y*WIDTH+x]=ink
    }
  }
  return pixels
}

// A still view, without temporal flicker. The optional PAL approximation uses
// short horizontal filters and blends chroma with the preceding scanline.
// It does not model the precise VIC-II output, sync or a particular monitor.
export function renderMuc(data,{phase=-1, underlay=true, pal=true}={}) {
  const sources=(phase===-1 ? [0,1] : [phase]).map(p=>decodeField(data,p,underlay))
  const out=new Uint8ClampedArray(WIDTH*HEIGHT*4)
  const sum=new Float32Array(out.length), taps=[1,2,3,2,1]
  for (const src of sources) {
    const previous=new Float32Array(WIDTH*3)
    for (let i=0;i<src.length;i++) {
      const x=i%WIDTH, idx=src[i]
      const Y=pal ? .18*luma[src[i-(x>0)]]+.64*luma[idx]+.18*luma[src[i+(x<WIDTH-1)]] : 0
      for (let channel=0;channel<3;channel++) {
        let signal=rgb[idx][channel]
        if (pal) {
          let chroma=0
          for (let k=-2;k<=2;k++) {
            const j=src[i+Math.max(-x,Math.min(WIDTH-1-x,k))]
            chroma+=taps[k+2]*(rgb[j][channel]-luma[j])/9
          }
          const p=3*x+channel
          signal=Y+(i<WIDTH ? chroma : .5*(previous[p]+chroma))
          previous[p]=chroma
        }
        signal=Math.min(255,Math.max(0,signal))
        sum[4*i+channel]+=signal*signal
      }
    }
  }
  for (let i=0;i<out.length;i++) out[i]=i%4===3 ? 255 : Math.sqrt(sum[i]/sources.length)
  return out
}
