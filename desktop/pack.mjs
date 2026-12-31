// npm run pack builds for the current host. To use an already verified,
// extracted Electron distribution pass <directory> <platform> <arch>.
import {createRequire} from 'node:module'
import path from 'node:path'
import fs from 'node:fs'
import {execFileSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'

const require=createRequire(import.meta.url)
const meta=require('./package.json')
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
const [source,platform=process.platform,arch=process.arch]=process.argv.slice(2)
if (!['linux','win32','darwin'].includes(platform) || !['x64','arm64'].includes(arch))
  throw Error('Unsupported platform or architecture')
const mac=platform==='darwin'
const runtime=source || path.resolve(require('electron'),mac?'../../../..':'..')
const version=fs.readFileSync(path.join(runtime,'version'),'utf8').trim()
if (version!==meta.devDependencies.electron) throw Error('Unexpected Electron distribution '+version)
const root=path.resolve(process.env.OMEGATERM_PACK_ROOT || 'dist','OmegaTerm-'+platform+'-'+arch)
if (fs.existsSync(root)) throw Error('Move the previous build out of '+root+' before repacking')
const copy=(from,to)=>fs.cpSync(from,to,{recursive:true,verbatimSymlinks:true})
copy(runtime,root)
const contents=root+'/OmegaTerm.app/Contents'
if (mac) fs.renameSync(root+'/Electron.app',root+'/OmegaTerm.app')
const resources=mac ? contents+'/Resources' : root+'/resources'
const dest=resources+'/app'
fs.rmSync(resources+'/default_app.asar',{force:true})
fs.mkdirSync(dest)
for (const f of ['main.cjs','network.cjs','preload.cjs','ui','residfp']) copy(f,dest+'/'+f)
// Keep the module's corresponding source and rebuild instructions with it.
for (const f of ['pack.mjs','icon256.png','package.json','package-lock.json','README.md'])
  copy(f,dest+'/residfp/desktop-build/'+f)
copy('../tools/desktop.py',dest+'/residfp/desktop-build/desktop.py')
copy('residfp/COPYING',root+'/LICENSE-reSIDfp.txt')
copy('../directory/boards.csv',dest+'/boards.csv')
copy('../LICENSE',dest+'/LICENSE')
copy('../LICENSE',root+'/LICENSE-OmegaTerm.txt')
copy('README.md',root+'/README.md')
const {devDependencies,scripts,...info}=meta
fs.writeFileSync(dest+'/package.json',JSON.stringify(info,null,2))
const png=fs.readFileSync('icon256.png')

if (platform==='win32') {
  const {NtExecutable,NtExecutableResource,Resource,Data}=await import('resedit')
  const exe=NtExecutable.from(fs.readFileSync(root+'/electron.exe'),{ignoreCert:true})
  const resources=NtExecutableResource.from(exe)
  const entries=resources.entries
  const head=Buffer.from('00000100010000000000010020000000000016000000','hex')
  head.writeUInt32LE(png.length,14)
  const ico=Data.IconFile.from(Buffer.concat([head,png]))
  for(const entry of Resource.IconGroupEntry.fromEntries(entries)) {
    Resource.IconGroupEntry.replaceIconsForResource(entries,entry.id,entry.lang,ico.icons.map(icon=>icon.data))
  }
  for(const vi of Resource.VersionInfo.fromEntries(entries)) {
    const [a,b,c]=meta.version.split('.').map(Number)
    vi.setFileVersion(a,b,c,0,1033)
    vi.setProductVersion(a,b,c,0,1033)
    vi.setStringValues({lang:1033,codepage:1200},{
      CompanyName:meta.author, FileDescription:'OmegaTerm Desktop', InternalName:'OmegaTerm',
      ProductName:'OmegaTerm', OriginalFilename:'OmegaTerm.exe',
      LegalCopyright:'Copyright 2026 emanuelelaface and contributors'
    })
    vi.outputToResourceEntries(entries)
  }
  resources.outputResource(exe)
  fs.writeFileSync(root+'/OmegaTerm.exe',Buffer.from(exe.generate()))
  fs.unlinkSync(root+'/electron.exe')
  if (fs.existsSync(root+'/electron_wer.dll')) fs.renameSync(root+'/electron_wer.dll',root+'/OmegaTerm_wer.dll')
} else if (mac) {
  function chunk(name,data) {
    const header=Buffer.alloc(8)
    header.write(name)
    header.writeUInt32BE(data.length+8,4)
    return Buffer.concat([header,data])
  }
  const icns=chunk('icns',Buffer.concat([chunk('ic08',png),chunk('ic09',fs.readFileSync('ui/icon.png'))]))
  fs.writeFileSync(resources+'/electron.icns',icns)
  fs.renameSync(contents+'/MacOS/Electron',contents+'/MacOS/OmegaTerm')
  const frameworks=contents+'/Frameworks'
  for (const helper of fs.readdirSync(frameworks).filter(f=>f.startsWith('Electron Helper') && f.endsWith('.app'))) {
    const folder=frameworks+'/'+helper+'/Contents'
    const oldName=helper.slice(0,-4), newName=oldName.replace('Electron','OmegaTerm')
    fs.renameSync(folder+'/MacOS/'+oldName,folder+'/MacOS/'+newName)
    const xml=fs.readFileSync(folder+'/Info.plist','utf8')
      .replaceAll('com.github.Electron','io.github.emanuelelaface.omegaterm')
      .replaceAll('Electron Helper','OmegaTerm Helper')
    const plist=xml.includes('<key>CFBundleExecutable</key>') ? xml :
      xml.replace('<dict>', '<dict><key>CFBundleExecutable</key><string>'+newName+'</string>')
    fs.writeFileSync(folder+'/Info.plist',plist)
    fs.renameSync(frameworks+'/'+helper,frameworks+'/'+newName+'.app')
  }
  const xml=fs.readFileSync(contents+'/Info.plist','utf8')
    .replaceAll('com.github.Electron','io.github.emanuelelaface.omegaterm')
    .replaceAll('<string>Electron</string>','<string>OmegaTerm</string>')
    .replaceAll('<string>'+version+'</string>','<string>'+meta.version+'</string>')
    .replace(/<key>ElectronAsarIntegrity<\/key>[\s\S]*?<\/dict>\s*<\/dict>/,
      '<key>NSLocalNetworkUsageDescription</key><string>Connect to a BBS on your local network.</string>')
  fs.writeFileSync(contents+'/Info.plist',xml)
  const bundle=root+'/OmegaTerm.app'
  if (process.platform==='darwin') execFileSync('codesign',['--force','--deep','--sign','-',bundle])
  else execFileSync(process.env.RCODESIGN || 'rcodesign',['sign',bundle],{stdio:'inherit'})
} else {
  fs.renameSync(root+'/electron',root+'/omegaterm')
  fs.writeFileSync(root+'/AppRun','#!/bin/sh\ncd "$(dirname "$0")" || exit 1\nexec ./omegaterm "$@"\n',{mode:0o755})
  copy('icon256.png',root+'/omegaterm.png')
  copy('icon256.png',root+'/.DirIcon')
  fs.writeFileSync(root+'/omegaterm.desktop',[
    '[Desktop Entry]','Name=OmegaTerm','Type=Application','Exec=omegaterm',
    'Icon=omegaterm','Categories=Network;','Terminal=false',''
  ].join('\n'))
}
console.log(root)
