'use strict'
// Real renderer, preload, IPC, TCP listener and keyboard. Only localhost
// participates. Use a throwaway profile so user entries stay untouched.
const {app, BrowserWindow} = require('electron')
const net = require('node:net')
const {once} = require('node:events')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const assert = require('node:assert/strict')
const delay = ms => new Promise(resolve=>setTimeout(resolve,ms))
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'omega-smoke-'))
app.setPath('userData',dir)
const server=net.createServer()
const failures=[]
app.on('web-contents-created',(_e,web)=>{
  web.on('console-message',event=>{
    if (event.level==='error') failures.push(event.message)
  })
})
require('../main.cjs')
async function run() {
  await app.whenReady()
  const win=BrowserWindow.getAllWindows()[0]
  win.setContentSize(1000,760)
  const web=win.webContents
  if (web.isLoading()) await once(web,'did-finish-load')
  const js=code=>web.executeJavaScript(code,true)
  const wait=async code=>{
    for(let i=0;i<200;i++) {
      if(await js(code)) return
      await delay(25)
    }
    throw Error('Timed out waiting for '+code+' · '+await js('document.body.innerText'))
  }
  const key=(key,ctrlKey=false)=>js('document.body.dispatchEvent(new KeyboardEvent("keydown",'+
    JSON.stringify({key,ctrlKey,bubbles:true,cancelable:true})+'))')
  await wait('document.querySelectorAll(".board").length===5')
  assert.equal(await js('typeof require'), 'undefined')
  await key('ArrowLeft')
  assert.equal(await js('page.textContent'),'32')
  await key('Home')
  await key('s')
  await js('var input=document.querySelector("input"); input.value="solidstate"; input.dispatchEvent(new Event("input")); document.querySelector(".option").click()')
  assert.equal(await js('document.querySelector(".selected b").textContent'),'SolidState')
  await key('p')
  await key('F3')
  await js('var editFields=document.querySelectorAll("input"); editFields[0].value="Test"; editFields[1].value="127.0.0.1"; form.requestSubmit()')
  await wait('!document.querySelector("dialog").open')
  assert.equal(await js('document.querySelector(".selected b").textContent'),'Test')
  await key('c')
  web.reload()
  await once(web,'did-finish-load')
  await wait('document.querySelectorAll(".board").length===5')
  await key('p')
  assert.equal(await js('document.querySelector(".selected b").textContent'),'Test')
  assert.equal(await js('col80.getAttribute("aria-pressed")'),'true')
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  const addr='127.0.0.1:'+server.address().port
  const get=once(server,'connection')
  await key('F1')
  await js('document.querySelector("input").value="'+addr+'"; form.requestSubmit()')
  const [socket]=await get
  await wait('state.textContent==="Connected"')
  const rx=[]
  socket.on('data',data=>rx.push(...data))
  async function expect(bytes) {
    for(let i=0;i<200 && rx.length<bytes.length;i++) await delay(10)
    assert.deepEqual(rx.splice(0,bytes.length),bytes)
  }
  await key('Backspace')
  await expect([20])
  socket.write(Buffer.from([255,162,254,255,164]))
  await expect([...Buffer.from('RTOMEGATERM 1.0 UCI'.padEnd(22)),0,8])
  socket.write(Buffer.from([1,254,147,142,5,255,176,79,5,88,255,180,254]))
  await expect([2,80,25,0,6])
  await delay(70)
  assert.equal(await js('document.querySelector("#screen").width'),640)
  assert.equal(await js('document.querySelector("#screen").getContext("2d").getImageData(632,40,8,8).data.some((v,i)=>i%4===0 && v===255)'),true)
  // Check the real Web Audio samples from a SID stream without a volume write.
  await js(`globalThis.sidPeak=0
    globalThis.copySamples=AudioBuffer.prototype.copyToChannel
    AudioBuffer.prototype.copyToChannel=function(samples,...rest) {
      for (const v of samples) sidPeak=Math.max(sidPeak,Math.abs(v))
      return copySamples.call(this,samples,...rest)
    }; true`)
  socket.write(Buffer.from([255,132,7,0,0,0,82,32,33,240,255,...Array(49).fill([4,0,0,0,0,255]).flat()]))
  await expect([1])
  await wait('progress.innerText.includes("reSIDfp") && sidPeak>0.01')
  await js('AudioBuffer.prototype.copyToChannel=copySamples; true')
  await key(' ')
  socket.write(Buffer.from([0,255,163,132,254]))
  await expect([0])
  // Use real IPC and local TCP for automatic SID04 selection and SID03 compatibility. No audio
  // file or external server is required. The payload is digital silence.
  socket.write(Buffer.from([255,163,135,254,255,163,136,254,255,136,2]))
  await expect([1,1,45])
  const record=Buffer.alloc(768,0x37)
  const last=Buffer.from(record)
  last[767]=255
  socket.write(record.subarray(0,45))
  socket.write(record.subarray(45))
  await expect([1])
  await wait('progress.innerText.includes("Mahoney 22 kHz")')
  await key(' ')
  await expect([255])
  socket.write(Buffer.concat([record,last,Buffer.from([254,255,163,130,254])]))
  await expect([0,2])
  socket.write(Buffer.from([255,135,1]))
  await expect([62])
  socket.write(Buffer.concat([record,record,last]))
  await expect([1,1,0])
  socket.write(Buffer.from([254]))
  await wait('progress.hidden')
  socket.write(Buffer.from([255,134,240,65,66,67,0]))
  await wait('document.querySelector("dialog").open')
  await js('document.querySelector("#actions button").click()')
  await expect([66])
  socket.write(Buffer.from([0,0,0,0,0,0,255,130,100,0,1]))
  await delay(60)
  const closed=once(socket,'close')
  await key('Escape')
  await closed
  assert.equal(await js('home.hidden'),false)
  const next=once(server,'connection')
  await key('r')
  const [other]=await next
  await wait('state.textContent==="Connected"')
  other.write(Buffer.from([255,131,254,253,17]))
  await wait('progress.innerText.includes("PCM")')
  const reply=once(other,'data')
  await key(' ')
  assert.deepEqual([...(await reply)[0]],[255])
  await key('F1',true)
  await wait('!home.hidden')
  other.destroy()
  server.close()
  await once(server,'close')
  await key('r')
  await wait('!home.hidden && notice.textContent.includes("refused")')
  assert.deepEqual(failures,[])
  console.log('PASS Electron · directory, edit, persistence, real TCP, PETSCII, Turbo56K, escape, redial, reSIDfp, Mahoney 22/16 kHz, audio cancel, refused connection')
}
const timeout=setTimeout(()=>{ console.error('Smoke test timed out',failures); app.exit(1) },30000)
run().then(()=>{
  clearTimeout(timeout)
  app.exit(0)
},err=>{ console.error(err,failures); app.exit(1) })
