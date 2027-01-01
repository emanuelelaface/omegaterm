// Keys and taps for phones and tablets. Their own keyboard only opens for a
// text field, and it has no cursor keys, no F keys and no ←

const cursor=['Left','Up','Down','Right'].map(way=>['Arrow'+way,3])
const bottom=[['Page',3],['←',3],['Space',7],'.',['Enter',5]]
// Two pages of rows 20 units wide. A key takes 2 units unless it says otherwise
export const pages=[
  ['F1','F3','F5','F7',...cursor,...'1234567890',...'qwertyuiop',...'asdfghjkl',
    ['Shift',3],...'zxcvbnm',['Backspace',3],...bottom],
  ['F2','F4','F6','Stop',...cursor,...'1234567890',...'!"#$%&\'()@',...'+-*/=:;<>',
    ['Home',4],...',?£↑[]',['Backspace',4],...bottom]
]
const labels={Space:'SPACE',Enter:'RETURN',Backspace:'DEL',Shift:'SHIFT',Stop:'STOP',Home:'HOME'}

// send() gets what a keydown event of the real key would report
export function keyboard(root,send) {
  let page=0, shift=0, before=0
  function show() {
    root.replaceChildren(...pages[page].map(key=>{
      const [name,size=2]=[key].flat(), button=document.createElement('button')
      button.dataset.key=name
      if (name.length>1) button.className='named'
      // The rows of nine keys start half a key further in
      button.style.gridColumn=(name==='a' || name==='+' ? '2 / ' : '')+'span '+size
      if (name.startsWith('Arrow')) button.ariaLabel='Cursor '+name.slice(5).toLowerCase()
      else button.textContent=name==='Page' ? (page ? 'ABC' : '?!#') : labels[name] ?? name.toUpperCase()
      return button
    }))
    mark()
  }
  function mark() {
    const button=root.querySelector('[data-key=Shift]')
    button?.setAttribute('aria-pressed',String(!!shift))
    button?.classList.toggle('lock',shift===2)
  }
  function press(name) {
    if (name==='Page') { page^=1; shift=0; return show() }
    if (name==='Shift') {
      // Once for the next key, twice to lock
      const now=performance.now()
      shift=!shift ? 1 : shift===1 && now-before<400 ? 2 : 0
      before=now
      return mark()
    }
    const key=name==='Space' ? ' ' : shift && name.length===1 ? name.toUpperCase() : name
    send(name==='Stop' ? {key:'c',ctrlKey:true} : {key,shiftKey:!!shift})
    if (shift===1) { shift=0; mark() }
  }
  root.onpointerdown=e=>{
    const button=e.target.closest('button')
    if (!button || button.matches('.down')) return
    e.preventDefault()
    const name=button.dataset.key
    let timer
    button.classList.add('down')
    button.onpointerup=button.onpointercancel=button.onlostpointercapture=()=>{
      clearTimeout(timer)
      button.classList.remove('down')
    }
    button.setPointerCapture(e.pointerId)
    press(name)
    // The keys that repeat on a C64, without the space bar: it stops the audio
    if (/^(Arrow|Backspace)/.test(name))
      timer=setTimeout(function again() { press(name); timer=setTimeout(again,120) },450)
  }
  // Screen readers click without a pointer
  root.onclick=e=>{
    const button=e.target.closest('button')
    if (button && !e.detail) press(button.dataset.key)
  }
  root.oncontextmenu=e=>e.preventDefault()
  // No click for a finger. After a hang-up it would land on the directory
  root.ontouchstart=e=>e.preventDefault()
  show()
}

const words={RETURN:'Enter',ENTER:'Enter',SPACE:' ',DEL:'Backspace','←':'←'}
const low='@abcdefghijklmnopqrstuvwxyz[£]↑←'

// The keys that a row of text offers, in order. Each one covers the words after it
function offers(s,y) {
  const start=y*s.cols, inks=s.inks.subarray(start,start+s.cols)
  let text='', reverse=''
  for (const c of s.chars.subarray(start,start+s.cols)) {
    const code=c&127
    // Graphics read as walls
    text+=code<32 ? (s.mixed ? low[code] : low[code].toUpperCase()) :
      code<64 || (s.mixed && code>64 && code<91) ? String.fromCharCode(code) : '|'
    reverse+=c>>7
  }
  const found=[]
  const add=(at,size,key,stop=/\||  /)=>found.push({at,size,key:words[key] ?? key.toLowerCase(),stop})
  // A letter alone in reverse video, as in the menus of RetroBBS
  for (const {0:run,index} of reverse.matchAll(/1+/g)) {
    const key=text.slice(index,index+run.length).replace(/[| ]/g,'')
    if (/^\w$/.test(key)) add(index,run.length,key,/\|/)
  }
  // A letter in brackets or a key by its name
  for (const m of text.matchAll(/[[(<](\w)[\])>]|\[?\b(RETURN|ENTER|SPACE|DEL)\b\]?|←/g))
    add(m.index,m[0].length,m[1] ?? m[2] ?? m[0])
  // An initial in another color than the rest of its word
  for (const m of text.matchAll(/(^|[ |])([A-Z])(?=[a-z]{2})/g)) {
    const at=m.index+m[1].length
    if (inks[at]!==inks[at+1] && inks[at+1]===inks[at+2]) add(at,1,m[2])
  }
  // A letter or number in front of a menu line
  const line=text.match(s.mixed ? /^[ >]{0,2}([A-Z\d])(?: +(?=[A-Z\d])|[.)])/ : /^[ >]{0,2}([A-Z\d])(?:  |[.)])/)
  if (line && !found.some(k=>k.at<line[0].length)) add(0,line[0].length,line[1],/\|/)
  found.sort((a,b)=>a.at-b.at)
  found.forEach((k,i)=>{
    const from=k.at+k.size, rest=text.slice(from,found[i+1]?.at), stop=rest.search(k.stop)
    k.end=from+(stop<0 ? rest.length : stop)
    k.label=text.slice(k.at,k.end).replace(/[[\]()<>|\s]+/g,' ').replace(/\/$/,'').trim()
  })
  return {text,found}
}

// What a finger at this column and row means. Both can be fractions
export function hint(s,x,y) {
  if (s.mucScreen || (s.mode && !s.split)) return {key:' ',label:'SPACE'}
  const row=Math.floor(y), side=y-row<.5 ? -1 : 1
  for (const r of [row,row+side,row-side]) {
    if (r<(s.mode ? s.split : 0) || r>24) continue
    const {text,found}=offers(s,r), key=found.findLast(k=>k.at<=x)
    if (key && x<key.end) return key
    // A finger is wider than a row. An empty place belongs to the rows beside it
    if (/[^ |]/.test(text.slice(Math.max(0,x-1),x+2))) return
  }
}
