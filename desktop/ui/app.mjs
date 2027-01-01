import {directory,groups,keyCode} from './controls.mjs'
import {landscape,logo} from './art.mjs'
import {Terminal} from './protocol.mjs'
import {colors} from './screen.mjs'
import {Player} from './audio.mjs'

const $=id=>document.getElementById(id)
// Electron's preload opens the connections. In a browser web.mjs does, and
// listOnly is set: the web server only calls the BBSes in its list
const api=window.omega ?? await import('./web.mjs'), audio=new Player()
const modal=document.querySelector('dialog')
const settings={cols:40,sound:true,crt:false,edits:{},last:''}
try { Object.assign(settings,JSON.parse(localStorage.getItem('omega.v1'))) } catch {}
function persist() {
  try { localStorage.setItem('omega.v1',JSON.stringify(settings)) }
  catch { notice('Preferences are only available for this session') }
}
const csv=await api.catalog()
let boards=directory(csv,settings.edits), index=0, attempt=0, call=null, noticeTimer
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
$('full').onclick=()=>api.fullscreen()
$('col40').onclick=()=>change('cols',40)
$('col80').onclick=()=>change('cols',80)
$('prev').onclick=()=>select(index-5)
$('next').onclick=()=>select(index+5)
function highlight(i) {
  index=i
  Array.from($('list').children).forEach((el,k)=>el.classList.toggle('selected',k===index%5))
}
function select(i) {
  const step=i<index ? -1 : 1
  index=(i+boards.length)%boards.length
  if (api.listOnly) for (let n=boards.length; n && !boards[index].address; n--)
    index=(index+step+boards.length)%boards.length
  const page=Math.floor(index/5)
  $('page').textContent=label(page+1)
  $('groupName').textContent=boards[index].label
  $('list').replaceChildren()
  boards.slice(page*5,page*5+5).forEach((board,k)=>{
    const button=node('button',undefined,'board'+(board.address?'':' empty'))
    const text=node('span',undefined,'identity')
    text.append(node('b',board.name||'Empty slot'),node('small',board.address||'Add a BBS'))
    button.append(node('span',k+1,'number'),text,node('span',board.address?'CONNECT':'ADD','connect'))
    button.onclick=()=>choose(board.index)
    button.onpointermove=()=>highlight(board.index)
    button.onfocus=()=>highlight(board.index)
    button.oncontextmenu=e=>{ e.preventDefault(); highlight(board.index); edit() }
    $('list').append(button)
  })
  highlight(index)
}
function choose(i) {
  if (api.listOnly && !boards[i].address) return
  highlight(i)
  if (boards[i].address) dial(boards[i].address)
  else edit()
}
function group(key) { select(boards.findIndex(b=>b.key===key)) }
function popup(heading) {
  notice('')
  $('heading').textContent=heading
  $('fields').replaceChildren()
  $('actions').replaceChildren()
  $('validation').hidden=true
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
async function validated(input) {
  const result=await api.normalize(input.value)
  if (!input.isConnected || !modal.open) return
  if (!result) {
    $('validation').hidden=false
    $('validation').textContent='Enter a host or IP and a port from 1 to 65535.'
    input.focus()
  }
  return result
}
function direct() {
  if (api.listOnly) return
  popup('Direct dial')
  const host=field('Host or IP address',settings.last,300,'bbs.example:6400')
  $('fields').append(node('p','Raw TCP · Default port 6400 · No encryption'))
  action('Connect',async()=>{
    const a=await validated(host)
    if (a) { modal.close(); dial(a) }
  },true)
  host.select()
  host.focus()
}
function edit() {
  if (api.listOnly) return
  const board=boards[index]
  popup('Edit slot · '+label(Math.floor(index/5)+1)+' / '+(index%5+1))
  const name=field('BBS name',board.name,40)
  const host=field('Host or IP address',board.address,300,'bbs.example:6400')
  function update(value) {
    if (value) settings.edits[index]=value
    else delete settings.edits[index]
    boards=directory(csv,settings.edits)
    persist()
    modal.close()
    select(index)
  }
  if (settings.edits[index]) action('Restore',()=>update(null))
  if (board.address) action('Clear',()=>update({name:'',address:''}))
  action('Save',async()=>{
    const a=await validated(host)
    if (a) update({name:name.value.trim()||a,address:a})
  },true)
  name.focus()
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
  for (const [key,title,pages] of groups) {
    const first=boards.findIndex(b=>b.key===key)/5+1
    const opt=option(title,'Pages '+label(first)+'–'+label(first+pages-1),()=>group(key))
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
  for (const [left,right] of [
    ['↑ ↓  /  ← →','Select a BBS / turn page'],['1–5  /  Enter','Dial numbered or selected BBS'],
    ['Space  /  Home  /  P','Next group / first / personal'],
    api.listOnly ? ['S','Search'] : ['F1  /  F3  /  S','Direct dial / edit / search'],
    ['R  /  C','Redial / toggle columns'],['Esc · Ctrl+F1 · F8','Hang up and return'],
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
$('dial').onclick=direct
$('edit').onclick=edit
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
    api.send(c.id,bytes)
  }
  c.term=new Terminal(settings.cols,{send,audio,notice,
    offer:name=>{
      popup('Incoming file')
      $('fields').append(node('p','Receive '+name+' from '+addr+'? Choose a save location after the transfer.'))
      const decide=ok=>{
        modal.close()
        if (call===c) { c.term.accept(ok); pump(c) }
      }
      modal.oncancel=e=>{ e.preventDefault(); decide(false) }
      action('Decline',()=>decide(false))
      action('Receive',()=>decide(true),true)
    },
    save:(name,data)=>save(c,name,data)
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
  api.dial(c.id,addr)
}
async function save(c,name,data) {
  const msg=await api.save(name,data)
  if (c===call) notice(msg)
}
$('program').onclick=()=>{ if (call?.term.program) save(call,'OmegaTerm.prg',call.term.program) }
$('charset').onclick=()=>{
  if (!call) return
  call.term.screen.mixed=!call.term.screen.mixed
  render(call)
}
function hangup(message='') {
  if (!call) return
  api.hangup(call.id)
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
}
$('hangup').onclick=()=>hangup()

function pump(c) {
  if (call!==c || c.wake || c.term.state==='offer') return
  // A server can wait for the final zero before sending CMDOFF.
  // Playback completion must wake the parser even without new TCP data.
  c.term.pollAudio()
  const deadline=performance.now()+7
  let consumed=0
  while (c.queue.length) {
    const data=c.queue[0]
    const end=c.term.consume(data,c.offset,deadline)
    consumed+=end-c.offset
    c.offset=end
    if (c.offset!==data.length) break
    c.queue.shift()
    c.offset=0
    if (performance.now()>=deadline || c.term.state==='offer') break
  }
  if (consumed) api.consumed(c.id,consumed)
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
api.listen((id,type,data)=>{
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
document.addEventListener('keydown',e=>{
  if (e.key==='F11') { e.preventDefault(); api.fullscreen(); return }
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
  if (e.ctrlKey || e.metaKey || e.altKey || k==='tab') return
  if (k==='enter' && e.target.matches('button:focus-visible:not(.board)')) return
  e.preventDefault()
  if (/^[1-5]$/.test(k)) choose(index-index%5+Number(k)-1)
  else if (k==='enter') choose(index)
  else if (k==='arrowdown') select(index+1)
  else if (k==='arrowup') select(index-1)
  else if (['arrowright','pagedown','+','='].includes(k)) select(index+5)
  else if (['arrowleft','pageup','-'].includes(k)) select(index-5)
  else if (k==='home') select(0)
  else if (k===' ') group(groups[(groups.findIndex(g=>g[0]===boards[index].key)+1)%groups.length][0])
  else if (k==='p') group('Personal')
  else if (k==='c') change('cols',settings.cols===40?80:40)
  else if (k==='s' || k==='/') search()
  else if (k==='r') $('redial').click()
  else if (k==='?') $('help').click()
  else if (k==='f1') direct()
  else if (k==='f3') edit()
})
logo($('logo'))
new ResizeObserver(()=>{ if ($('sky').clientHeight) landscape($('sky')) }).observe($('sky'))
prefs()
select(0)
