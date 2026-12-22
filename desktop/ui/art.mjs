// Two tiny canvases keep the title and the skyline on the same pixel grid.
const mark=[
  '....########....','..############..','.####......####.','####........####',
  '###..........###','###..........###','###..........###','####........####',
  '.####......####.','..####....####..','...###....###...','#######..#######','#######..#######'
]
const letters={
  O:'3e7f63636363637f3e',M:'63777f7f6b63636363',E:'7f7f60607e60607f7f',
  G:'3f7f60606f63637f3e',A:'1c3e7763637f7f6363',T:'7f7f1c1c1c1c1c1c1c',R:'7e7f63637f7e6c6663'
}
export function logo(el) {
  const g=el.getContext('2d')
  for(const off of [1,0]) {
    mark.forEach((row,y)=>{
      g.fillStyle=off ? '#2672ab' : y<3 ? '#a9fff1' : '#59f2dc'
      Array.from(row).forEach((v,x)=>{ if(v==='#') g.fillRect(x,y+off,1,1) })
    })
    Array.from('OMEGATERM').forEach((c,i)=>{
      letters[c].match(/../g).forEach((row,y)=>{
        g.fillStyle=off ? '#636aca' : y<5 ? '#ffffff' : '#dfe4ff'
        for(let x=0;x<7;x++) if(parseInt(row,16)&(64>>x)) g.fillRect(22+9*i+x,2+y+off,1,1)
      })
    })
  }
}
export function landscape(el) {
  const g=el.getContext('2d')
  const h=el.height=76, w=el.width=Math.round(h*el.clientWidth/el.clientHeight)
  let seed=4447
  const rnd=()=>((seed=seed*16807%2147483647)/2147483647)
  function box(x,y,color,width=1,height=1) {
    g.fillStyle=color
    g.fillRect(Math.floor(x),Math.floor(y),width,height)
  }
  const cx=Math.floor(.8*w), cy=33
  for(let y=0;y<h;y++) {
    const k=Math.floor(Math.pow(y/h,2.1)*12)/12
    box(0,y,'rgb('+(15+89*k)+','+(18+44*k)+','+(47+129*k)+')',w)
  }
  for(let i=0;i<w/1.6;i++) {
    const x=rnd()*w, y=rnd()*h
    box(x,y,['#636ac7','#8389ef','#a690ee','#50569e'][i%4])
  }
  for(const [a,b,r] of [[.55,48,1],[.62,22,2],[.74,9,1],[.91,36,2],[.86,15,1],[.95,9,1]]) {
    const x=Math.floor(a*w)
    box(x-r,b,'#7dcff8',r*2+1)
    box(x,b-r,'#b3c9f8',1,r*2+1)
    box(x,b,'#ffffff')
  }
  for(const [a,y,size] of [[.68,29,25],[.945,24,17],[.57,14,9]]) {
    for(let i=0;i<size;i++) box(a*w+i,y-i*.46,['#f9f9ff','#80b8ff','#7b7ee9','#5457ad','#3c3b83'][Math.floor(5*i/size)],2)
  }
  function ring(front) {
    for(let y=-23;y<=23;y++) for(let x=-53;x<=53;x++) {
      const v=y+x*.32
      if ((v>0)!==front) continue
      const d=Math.hypot(x,v*5.1)
      if (d>=32 && d<=49 && !(d>41 && d<44))
        box(cx+x,cy+y,d>47 ? '#e5ccff' : d>43 ? '#9886f6' : d>37 ? '#fff1be' : d>35 ? '#ffac90' : '#e575b4')
    }
  }
  ring(false)
  const tones=['#fff6bb','#ffd08b','#ff977c','#fa7290','#dc62ae','#ab56cb','#794cc3','#573fa2','#3b317d']
  for(let y=-25;y<=25;y++) for(let x=-25;x<=25;x++) {
    const d=x*x+y*y
    if(d>625) continue
    const lat=y+x*.32+.003*x*x
    let i=lat < -19?0:lat< -14?1:lat< -12?2:lat< -10?1:lat< -5?2:lat< -3?3:
          lat<1?2:lat<6?3:lat<10?4:lat<12?5:lat<15?4:lat<18?5:lat<22?6:7
    if ((x-11)**2+(y-10)**2<400) i+=1
    if ((x-14)**2+(y-9)**2<205) i+=1
    if (d>545 && x+y<0) i=Math.max(0,i-1)
    if ((x+y)%2===0 && rnd()<.1) i++
    box(cx+x,cy+y,tones[Math.min(i,8)])
  }
  ring(true)
  for(let layer=0;layer<3;layer++) {
    let n=0
    for(let x=0;x<w;x++) {
      n=n*.9+rnd()-.5
      const y=h-12+layer*5-5*Math.cos(x*.063+layer*2)-2*Math.sin(x*.17)+n*1.6
      box(x,y,['#7b66d8','#514aad','#342f78'][layer],1,2)
      box(x,y+1,['#443b92','#292763','#18183e'][layer],1,30)
    }
  }
  const fade=g.createLinearGradient(0,0,w*.7,0)
  fade.addColorStop(0,'#10142f')
  fade.addColorStop(.58,'#10142ff7')
  fade.addColorStop(.77,'#10142fb0')
  fade.addColorStop(1,'#10142f00')
  g.fillStyle=fade
  g.fillRect(0,0,w,h)
}
