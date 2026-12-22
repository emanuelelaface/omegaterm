'use strict'
const net = require('node:net')

function address(input) {
  if (typeof input !== 'string' || input.length > 300) return null
  const raw = input.trim().replace(/^atd[tp]?(?:\s+|(?=\d{1,3}(?:\.\d{1,3}){3}(?::|$)|\[))/i, '')
  const match = raw.match(/^(?:\[([a-f\d:.]+)\]|([a-z\d_.-]+))(?::(\d{1,5}))?$/i)
  if (!match || (match[1] && net.isIP(match[1]) !== 6)) return null
  const host = match[1] || match[2]
  const port = Number(match[3] || 6400)
  if (!port || port > 65535 || host.length > 253 ||
      (!match[1] && host.split('.').some(s => !s || s.length > 63 || /^-|-$/.test(s)))) return null
  return {host, port, label: (match[1] ? '[' + host + ']' : host) + ':' + port}
}

const errors = {
  ENOTFOUND: 'Host not found', EAI_AGAIN: 'DNS lookup failed',
  ECONNREFUSED: 'Connection refused', ETIMEDOUT: 'Connection timed out',
  ECONNRESET: 'Connection reset by host', EHOSTUNREACH: 'Host unreachable',
  ENETUNREACH: 'Network unreachable', EACCES: 'Connection denied'
}

// Each socket belongs to a single dial attempt. Events from an old socket
// cannot reach the new session, even during DNS lookup or a rapid redial.
class Link {
  constructor(emit) { this.emit = emit }
  close() {
    clearTimeout(this.timer)
    this.socket?.destroy()
    this.socket = null
    this.id = null
  }
  open(id, input) {
    this.close()
    const target = address(input)
    if (!target) return this.emit(id, 'closed', 'Invalid host or port')
    const s = this.socket = new net.Socket()
    this.id = id
    this.pending = 0
    const timer = this.timer = setTimeout(() => {
      s.destroy(Object.assign(new Error('timeout'), {code:'ETIMEDOUT'}))
    }, 15000)
    let reason = 'Connection closed by host'
    s.setNoDelay(true)
    s.setKeepAlive(true, 30000)
    s.on('connect', () => {
      clearTimeout(timer)
      if (s === this.socket) this.emit(id, 'open', target.label)
    })
    s.on('data', bytes => {
      if (s !== this.socket) return
      this.pending += bytes.length
      if (this.pending >= 256 * 1024) s.pause()
      this.emit(id, 'bytes', bytes)
    })
    s.on('error', err => { reason = errors[err.code] || 'TCP error ' + (err.code || '') })
    s.on('close', () => {
      clearTimeout(timer)
      if (s !== this.socket) return
      this.socket = null
      this.emit(id, 'closed', reason)
    })
    s.connect(target.port, target.host)
  }
  consumed(id, size) {
    if (this.socket && this.id === id && Number.isSafeInteger(size) && size > 0) {
      this.pending = Math.max(0, this.pending - size)
      if (this.pending < 128 * 1024 && this.socket.isPaused()) this.socket.resume()
    }
  }
  write(id, bytes) {
    const s = this.socket
    if (!s?.writable || s.connecting || this.id !== id ||
        !(bytes instanceof Uint8Array) || bytes.length > 65536) return
    if (s.writableLength > 1048576) return s.destroy(new Error('Send queue full'))
    s.write(bytes)
  }
}
module.exports = {address, Link}
