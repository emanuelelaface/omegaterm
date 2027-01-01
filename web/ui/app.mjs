import {directory,groups,keyCode} from './controls.mjs'
import {landscape,logo} from './art.mjs'
import {Terminal} from './protocol.mjs'
import {colors} from './screen.mjs'
import {Player} from './audio.mjs'
import {hint,keyboard} from './touch.mjs'
import * as net from './network.mjs'

const $=id=>document.getElementById(id)
const audio=new Player()
const modal=document.querySelector('dialog')
// portrait, landscape: whether the keyboard on the screen is open
const settings={cols:40,sound:true,crt:false,last:'',portrait:true,landscape:false}
try { Object.assign(settings,JSON.parse(localStorage.getItem('omega.v1'))) } catch {}
function persist() {
  try { localStorage.setItem('omega.v1',JSON.stringify(settings)) }
  catch { notice('Preferences are only available for this session') }
}
const boards=directory(await net.catalog())
let index=0, attempt=0, call=null, callers=null, noticeTimer, aimTimer
const touch=matchMedia('(pointer:coarse)'), upright=matchMedia('(orientation:portrait)')
const side=()=>upright.matches ? 'portrait' : 'landscape'
const label=n=>String(n).padStart(2,'0')
function node(tag,text,cls) {
  const el=document.createElement(tag)
  if (text!==undefined) el.textContent=text
  if (cls) el.className=cls
  return el
}
function notice(text) {
  clearTimeout(noticeTimer)
  $('notice').textContent=text
  $('notice').hidden=!text
  if (text) noticeTimer=setTimeout(()=>{ $('notice').hidden=true },4700)
}
function state(text,cls='') {
  $('state').textContent=text
  $('state').className=cls
}
function prefs() {
  for (const n of [40,80]) {
    $('col'+n).setAttribute('aria-pressed',String(n===settings.cols))
    $('col'+n).disabled=!!call
  }
  for (const name of ['sound','crt']) $(name).setAttribute('aria-pressed',String(settings[name]))
  document.body.classList.toggle('crt',settings.crt)
  $('redial').disabled=!settings.last
  $('redial').title=settings.last ? 'Redial '+settings.last : 'No previous call'
  const typing=touch.matches && settings[side()]
  document.body.classList.toggle('typing',typing)
  $('keys').hidden=!typing
  $('keyboard').hidden=!touch.matches
  $('keyboard').setAttribute('aria-pressed',String(typing))
}
function change(name,value) {
  if (name==='cols' && call) return
  settings[name]=value
  if (name==='sound') audio.init(value)
  prefs()
  persist()
}
$('sound').onclick=()=>change('sound',!settings.sound)
$('crt').onclick=()=>change('crt',!settings.crt)
$('full').onclick=fullscreen
$('full').hidden=!document.fullscreenEnabled
$('keyboard').onclick=()=>change(side(),!settings[side()])
touch.onchange=upright.onchange=prefs
$('col40').onclick=()=>change('cols',40)
$('col80').onclick=()=>change('cols',80)
$('prev').onclick=()=>select(index-5)
$('next').onclick=()=>select(index+5)
function highlight(i) {
  index=i
  Array.from($('list').children).forEach((el,k)=>el.classList.toggle('selected',k===index%5))
}
// Every page has at least one BBS. Empty slots can only follow the last one
function select(i,step=-1) {
  do { index=(i+boards.length)%boards.length; i=index+step } while (!boards[index].address)
  const page=Math.floor(index/5)
  $('page').textContent=label(page+1)
  $('groupName').textContent=boards[index].label
  $('list').replaceChildren()
  boards.slice(page*5,page*5+5).filter(board=>board.address).forEach((board,k)=>{
    const button=node('button',undefined,'board')
    button.dataset.name=plain(board.name)
    const text=node('span',undefined,'identity')
    text.append(node('b',board.name),node('small',board.address))
    button.append(node('span',k+1,'number'),text,node('span','CONNECT','connect'))
    button.onclick=()=>choose(board.index)
    button.onpointermove=()=>highlight(board.index)
    button.onfocus=()=>highlight(board.index)
    $('list').append(button)
  })
  highlight(index)
  showCallers()
}
// The BBS of this server can say how many callers it has. They show next to its name
const plain=name=>name.toLowerCase().replace(/[^a-z0-9]/g,'')
function showCallers() {
  $('list').querySelector('.callers')?.remove()
  const row=callers && $('list').querySelector(`[data-name="${plain(callers.name)}"] .identity`)
  if (!row) return
  const el=node('small',undefined,callers.online ? 'callers open' : 'callers')
  el.append(node('span',callers.online+' online'),` ${callers.visits.toLocaleString('en')} visits`)
  row.append(el)
}
async function countCallers() {
  if (call || document.hidden) return
  const answer=await fetch('bbs.json',{cache:'no-store',signal:AbortSignal.timeout(8000)}).catch(()=>null)
  if (answer?.status===404) clearInterval(counting)
  callers=answer?.ok ? await answer.json().catch(()=>null) : null
  showCallers()
}
function choose(i) {
  if (!boards[i].address) return
  highlight(i)
  dial(boards[i].address)
}
function popup(heading) {
  notice('')
  $('heading').textContent=heading
  $('fields').replaceChildren()
  $('actions').replaceChildren()
  $('form').onsubmit=e=>e.preventDefault()
  modal.oncancel=null
  modal.showModal()
}
$('cancel').onclick=()=>modal.requestClose()
function field(caption,value,maxLength,placeholder='') {
  const label=node('label',caption), input=node('input')
  input.value=value
  input.maxLength=maxLength
  input.placeholder=placeholder
  input.autocomplete='off'
  input.spellcheck=false
  label.append(input)
  $('fields').append(label)
  return input
}
function action(text,fn,primary=false) {
  const button=node('button',text,primary?'primary':'')
  button.type=primary?'submit':'button'
  if (primary) $('form').onsubmit=e=>{ e.preventDefault(); fn() }
  else button.onclick=fn
  $('actions').append(button)
}
function option(title,sub,fn) {
  const b=node('button',undefined,'option')
  b.type='button'
  b.append(node('span',title),node('small',sub))
  b.onclick=()=>{ modal.close(); fn() }
  return b
}
$('group').onclick=()=>{
  popup('Directory groups')
  for (const [key,title] of groups) {
    const slots=boards.filter(b=>b.key===key)
    if (!slots.length) continue
    const first=slots[0].index
    const opt=option(title,'Pages '+label(first/5+1)+'–'+label((first+slots.length)/5),()=>select(first))
    if (key===boards[index].key) opt.classList.add('focus')
    $('fields').append(opt)
  }
}
function search() {
  popup('Find a BBS')
  const box=field('Name or address','',100,'Search the directory')
  const results=node('div')
  results.id='results'
  $('fields').append(results)
  let current=0
  function move(delta) {
    const n=results.querySelectorAll('button')
    if (!n.length) return
    current=(current+delta+n.length)%n.length
    n.forEach((b,k)=>b.classList.toggle('focus',k===current))
    n[current].scrollIntoView({block:'nearest'})
  }
  box.oninput=()=>{
    results.replaceChildren()
    const term=box.value.trim().toLowerCase()
    for (const b of boards) {
      if (!b.address || !(b.name+' '+b.address).toLowerCase().includes(term)) continue
      results.append(option(b.name,b.address,()=>select(b.index)))
    }
    if (!results.childElementCount) results.append(node('p','No matches'))
    current=0
    move(0)
  }
  box.onkeydown=e=>{
    if (e.key==='ArrowDown' || e.key==='ArrowUp') {
      e.preventDefault()
      move(e.key==='ArrowDown'?1:-1)
    }
    if (e.key==='Enter') {
      e.preventDefault()
      results.querySelector('.focus')?.click()
    }
  }
  box.oninput()
  box.focus()
}
$('help').onclick=()=>{
  popup('Keyboard')
  for (const [left,right] of touch.matches ? [
    ['DEL','RetroBBS terminal detection'],['SHIFT','Next key. Twice to lock it'],
    ['?!#','Symbols and more keys'],['▲ ▼ and DEL','Hold to repeat'],
    ['Tap a menu entry','Press its letter'],['Tap a [KEY] or ←','Press that key'],
    ['Tap a full picture','Press SPACE'],['SPACE','Stop the audio'],['F7','Cancel a file']
  ] : [
    ['↑ ↓  /  ← →','Select a BBS / turn page'],['1–5  /  Enter','Dial numbered or selected BBS'],
    ['Space  /  Home','Next group / first page'],
    ['S  /  R  /  C','Search / redial / toggle columns'],['Esc · Ctrl+F1 · F8','Hang up and return'],
    ['Backspace','RetroBBS terminal detection'],['Shift+Enter · Shift+Home','Line feed / clear'],
    ['Ctrl+Shift+L','Switch PETSCII character set'],['Ctrl or Alt + 1–8','Text colors'],
    ['Ctrl+9 / Ctrl+0','Reverse video on / off'],['Space / F7','Stop audio / cancel file'],
    ['Ctrl+M / Ctrl+G / F11','Audio / scanlines / full screen']
  ]) {
    const row=node('div',undefined,'shortcut')
    row.append(node('b',left),node('span',right))
    $('fields').append(row)
  }
}
$('search').onclick=search
$('redial').onclick=()=>{ if (settings.last) dial(settings.last) }

const canvas=$('screen'), context=canvas.getContext('2d',{alpha:false})
function draw(c) {
  const s=c.term.screen
  s.paint(c.pixels,c.blink)
  context.putImageData(c.image,0,0)
  $('monitor').style.backgroundColor=colors[s.border]
  $('program').hidden=!c.term.program
  $('charset').textContent=s.mixed?'Aa':'A◆'
  const f=c.term.file
  let msg=''
  if (c.term.stream) {
    const format=c.term.stream==='mahoney' ? 'Mahoney '+Math.round(c.term.mahoneyRate/1000)+' kHz' :
      c.term.stream==='pcm' ? 'PCM 4-bit 11 kHz' : 'SID · reSIDfp 8580'
    msg=format+(c.term.cancel?' · Stopping':' · Space to stop')
  }
  if (f && c.term.state!=='offer') msg=f.name+' · '+f.size+' bytes · F7 to cancel'
  if (c.closed) msg=c.closed+' · Esc for directory'
  if (!c.open && !c.closed) msg='Connecting to '+settings.last+' …'
  $('progress').textContent=msg
  $('progress').hidden=!msg
}
function render(c) {
  if (c!==call || c.raf) return
  c.raf=requestAnimationFrame(()=>{ c.raf=0; if (c===call) draw(c) })
}
function dial(addr) {
  if (call) return
  notice('')
  audio.init(settings.sound)
  settings.last=addr
  persist()
  canvas.width=settings.cols*8
  const image=context.createImageData(canvas.width,200)
  const c=call={id:++attempt,queue:[],offset:0,rx:0,tx:0,image,pixels:new Uint32Array(image.data.buffer),
    blink:true,open:false,closed:null}
  const send=bytes=>{
    if (c!==call || !c.open || c.closed) return
    c.tx+=bytes.length
    net.send(bytes)
  }
  c.term=new Terminal(settings.cols,{send,audio,notice,
    offer:name=>{
      popup('Incoming file')
      $('fields').append(node('p','Receive '+name+' from '+addr+'? Your browser saves it after the transfer.'))
      const decide=ok=>{
        modal.close()
        if (call===c) { c.term.accept(ok); pump(c) }
      }
      modal.oncancel=e=>{ e.preventDefault(); decide(false) }
      action('Decline',()=>decide(false))
      action('Receive',()=>decide(true),true)
    },
    save
  })
  $('home').hidden=true
  $('session').hidden=false
  $('host').textContent=addr
  $('hangup').lastElementChild.textContent='Hang up'
  $('stats').textContent='TCP/IP'
  state('Dialing','dialing')
  prefs()
  draw(c)
  c.timer=setInterval(()=>{
    if (c.open && !c.closed) {
      c.blink=!c.blink
      $('stats').textContent='↓ '+c.rx.toLocaleString('en-US')+' B   ↑ '+c.tx.toLocaleString('en-US')+' B'
      render(c)
    }
  },480)
  net.dial(c.id,addr)
}
function save(name,data) {
  const link=node('a')
  link.href=URL.createObjectURL(new Blob([data]))
  link.download=name
  link.click()
  setTimeout(()=>URL.revokeObjectURL(link.href),60000)
  notice('Saved in the browser downloads')
}
function fullscreen() {
  const root=document.documentElement
  const change=document.fullscreenElement ? document.exitFullscreen() : root.requestFullscreen?.()
  change?.catch(()=>{})
}
$('program').onclick=()=>{ if (call?.term.program) save('OmegaTerm.prg',call.term.program) }
$('charset').onclick=()=>{
  if (!call) return
  call.term.screen.mixed=!call.term.screen.mixed
  render(call)
}
function hangup(message='') {
  if (!call) return
  net.hangup()
  clearTimeout(call.wake)
  clearInterval(call.timer)
  cancelAnimationFrame(call.raf)
  audio.stop()
  call=null
  if (modal.open) modal.close()
  $('home').hidden=false
  $('session').hidden=true
  state('Offline')
  $('stats').textContent='TCP/IP  ·  Turbo56K 0.8'
  prefs()
  notice(message)
  // The BBS takes a moment to notice
  setTimeout(countCallers,2500)
}
$('hangup').onclick=()=>hangup()

function pump(c) {
  if (call!==c || c.wake || c.term.state==='offer') return
  // A server can wait for the final zero before sending CMDOFF.
  // Playback completion must wake the parser even without new TCP data.
  c.term.pollAudio()
  const deadline=performance.now()+7
  while (c.queue.length) {
    const data=c.queue[0]
    c.offset=c.term.consume(data,c.offset,deadline)
    if (c.offset!==data.length) break
    c.queue.shift()
    c.offset=0
    if (performance.now()>=deadline || c.term.state==='offer') break
  }
  if (c.term.state==='offer') {
    if (c.end) hangup(c.end)
    return
  }
  if (c.queue.length || c.term.state==='drain') {
    c.wake=setTimeout(()=>{ c.wake=null; pump(c) },c.term.audioBlocked ? 12 : 0)
  } else if (c.end) {
    if (!c.rx) return hangup(c.end+' · '+settings.last)
    if (c.term.stream) {
      audio.stop()
      c.term.stream=null
    }
    c.closed=c.end
    c.blink=false
    state('Closed')
    $('hangup').lastElementChild.textContent='Directory'
  }
  render(c)
}
net.listen((id,type,data)=>{
  const c=call
  if (!c || c.id!==id) return
  if (type==='open') {
    c.open=true
    state('Connected','open')
    $('host').textContent=data
  } else if (type==='bytes') {
    c.queue.push(data)
    c.rx+=data.length
  } else {
    c.end=data
    if (c.term.state==='offer') return hangup(data)
  }
  pump(c)
})

function sessionKey(e) {
  if (e.key==='Escape' || e.key==='F8' || (e.ctrlKey && e.key==='F1')) return hangup()
  const t=call.term
  if (!call.open || call.closed) return
  if (e.ctrlKey && e.shiftKey && e.key.toLowerCase()==='l') return $('charset').click()
  if (t.stream) {
    if (e.key===' ') { t.stopAudio(); render(call) }
    return
  }
  if (t.file) { if (e.key==='F7') t.file.cancel=true; return }
  const b=keyCode(e)
  if (b!==null && t.state==='text') t.io.send(Uint8Array.of(b))
}
keyboard($('keys'),e=>{ if (call && !modal.open) sessionKey(e) })
// The finger hides what it points at, so the key shows above it. It counts on release
function point(e) {
  if (e.pointerType==='mouse' || !e.isPrimary || (e.type==='pointermove' && !e.buttons)) return
  const x=e.offsetX/canvas.clientWidth, y=e.offsetY/canvas.clientHeight, t=call?.open && !call.closed && call.term
  let found=t && !modal.open && e.type!=='pointercancel' && x>=0 && x<1 && y>=0 && y<1 &&
    hint(t.screen,x*t.screen.cols,y*25)
  if (t?.stream && found?.key!==' ') found=null
  clearTimeout(aimTimer)
  const aim=$('aim')
  aim.hidden=!found
  if (!found) return
  aim.textContent=found.label
  const room=aim.parentElement.clientWidth-aim.offsetWidth
  aim.style.left=Math.max(0,Math.min(room,canvas.offsetLeft+e.offsetX-aim.offsetWidth/2))+'px'
  aim.style.top=canvas.offsetTop+e.offsetY+'px'
  if (e.type==='pointerup') {
    aimTimer=setTimeout(()=>{ aim.hidden=true },250)
    sessionKey({key:found.key})
  }
}
canvas.onpointerdown=canvas.onpointermove=canvas.onpointerup=canvas.onpointercancel=point
canvas.ontouchend=e=>{ if (e.cancelable) e.preventDefault() }
document.addEventListener('keydown',e=>{
  if (e.key==='F11') { e.preventDefault(); fullscreen(); return }
  if (call && (e.key==='F8'||(e.key==='F1' && e.ctrlKey))) {
    e.preventDefault()
    hangup()
    return
  }
  if (modal.open) return
  const k=e.key.toLowerCase()
  if (e.ctrlKey && (k==='m'||k==='g')) {
    e.preventDefault()
    $(k==='m'?'sound':'crt').click()
    return
  }
  if (call) { e.preventDefault(); sessionKey(e); return }
  // The browser keeps its own shortcuts. During a call F5 goes to the BBS
  if (e.ctrlKey || e.metaKey || e.altKey || ['tab','f5','f12'].includes(k)) return
  if (k==='enter' && e.target.matches(':is(a,button):focus-visible:not(.board)')) return
  e.preventDefault()
  if (/^[1-5]$/.test(k)) choose(index-index%5+Number(k)-1)
  else if (k==='enter') choose(index)
  else if (k==='arrowdown') select(index+1,1)
  else if (k==='arrowup') select(index-1)
  else if (['arrowright','pagedown','+','='].includes(k)) select(index+5)
  else if (['arrowleft','pageup','-'].includes(k)) select(index-5)
  else if (k==='home') select(0)
  else if (k===' ') select(Math.max(0,boards.findIndex(b=>b.index>index && b.key!==boards[index].key)))
  else if (k==='c') change('cols',settings.cols===40?80:40)
  else if (k==='s' || k==='/') search()
  else if (k==='r') $('redial').click()
  else if (k==='?') $('help').click()
})
logo($('logo'))
new ResizeObserver(()=>{ if ($('sky').clientHeight) landscape($('sky')) }).observe($('sky'))
$('pageCount').textContent=label(boards.length/5)
prefs()
select(0)
const counting=setInterval(countCallers,20000)
document.addEventListener('visibilitychange',countCallers)
countCallers()
