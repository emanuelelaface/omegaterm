// A browser cannot open TCP connections. The gateway described in ../README.md
// calls the BBS and carries its bytes over a WebSocket. It only calls the
// BBSes in boards.csv.
let listed=[], receive, socket

export async function catalog() {
  const reply=await fetch('boards.csv')
  if (!reply.ok) throw Error('boards.csv: HTTP '+reply.status)
  const csv=await reply.text()
  listed=csv.trim().split(/\r?\n/).slice(1).map(row=>row.split(',')[2])
  return csv
}
export function listen(callback) { receive=callback }

export function dial(id,address) {
  hangup()
  // The last address called may have left the list since then
  if (!listed.includes(address)) return receive(id,'closed','No longer in the list')
  const url=new URL('ws',document.baseURI)
  url.protocol=url.protocol.replace('http','ws')
  url.searchParams.set('token',address)
  const s=socket=new WebSocket(url)
  let open=false
  s.binaryType='arraybuffer'
  s.onopen=()=>{ open=true; receive(id,'open',address) }
  s.onmessage=e=>receive(id,'bytes',new Uint8Array(e.data))
  // The gateway closes with 1000 after the BBS and with 1011 if it gets no answer
  s.onclose=e=>receive(id,'closed',!open ? 'The web server could not place the call' :
    e.code===1000 ? 'Connection closed by host' : e.code===1011 ? 'No answer' : 'Connection lost')
}
export function hangup() {
  socket?.close()
  socket=null
}
export function send(bytes) { if (socket?.readyState===1) socket.send(bytes) }
