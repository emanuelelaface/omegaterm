export const groups=[
  ['RetroBBS','RetroBBS'],['C64','C64 / 128'],['Other','More PETSCII'],
  ['Amiga','Amiga'],['Issues','Connection issues'],['Personal','Personal']
]

// Pages of five slots. Like on the C64, each group starts on a new page
export function directory(csv) {
  const rows=csv.trim().split(/\r?\n/).slice(1).map(row=>row.split(','))
  const slots=[]
  for (const [key,label] of groups) {
    const add=(name,address)=>slots.push({index:slots.length,label,key,name,address})
    for (const [group,name,address] of rows) if (group===key && address) add(name,address)
    while (slots.length%5) add('','')
  }
  return slots
}

const keys = {
  Enter:13, Backspace:20, Delete:20, Insert:148, Home:19,
  ArrowRight:29, ArrowLeft:157, ArrowUp:145, ArrowDown:17,
  F1:133,F2:137,F3:134,F4:138,F5:135,F6:139,F7:136,
  '£':92,'↑':94,'←':95,Tab:9
}
export function keyCode({key,shiftKey,ctrlKey,altKey,metaKey}) {
  if (metaKey) return null
  if (ctrlKey || altKey) {
    if (/^[1-8]$/.test(key))
      return (altKey ? [129,149,150,151,152,153,154,155] : [144,5,28,159,156,30,31,158])[+key-1]
    if (ctrlKey && key==='9') return 18
    if (ctrlKey && key==='0') return 146
    if (ctrlKey && key.toLowerCase()==='c') return 3
    return null
  }
  if (shiftKey && key==='Enter') return 10
  if (shiftKey && key==='Home') return 147
  if (shiftKey && key==='Backspace') return 148
  if (shiftKey && key===' ') return 160
  if (Object.hasOwn(keys,key)) return keys[key]
  if (key.length!==1) return null
  const b=key.charCodeAt(0)
  if (b>=97 && b<=122) return b-32
  if (b>=65 && b<=90) return b+128
  return b>=32 && b<=95 ? b : null
}
