// Optional explicit snapshots. Storage contains only public random IDs, expiry,
// random IV and authenticated ciphertext. The independent key is never persisted.
const vault=(()=>{
 const el=id=>document.getElementById(id)
 const prefix='gg.snapshot.'
 const enc=new TextEncoder()
 const hex=bytes=>Array.from(bytes,n=>n.toString(16).padStart(2,'0')).join('')
 const random=n=>hex(crypto.getRandomValues(new Uint8Array(n)))
 const bytes=s=>Uint8Array.from(s.match(/../g)||[],v=>parseInt(v,16))
 const fail=()=>{throw Error('無法解鎖或副本已變更，請檢查帳號、解鎖碼與期限')}
 const get=id=>localStorage.getItem(prefix+id)
 const parse=raw=>JSON.parse(raw)
 const keyFor=raw=>crypto.subtle.importKey('raw',bytes(raw),'AES-GCM',false,['encrypt','decrypt'])
 let opened=null,ready=false,timeout,busy=false
 const clear=()=>{
 clearTimeout(timeout)
 opened=null
 for(const id of ['secret','issuedKey','edit'])el(id).value=''
 for(const id of ['history','offlineTitle','pendingCount'])el(id).replaceChildren()
 el('reader').hidden=el('issued').hidden=true
 }
 function show(){
 const view=active?.view
 el('vault').hidden=!ready||!!opened||!!active&&!view
 el('unlock').hidden=!!active
 for(const id of ['saveCopy','restore','erase'])el(id).hidden=!view
 }
 function reset(){clear();show()}
 function guard(version){
 if(version!==epoch||document.hidden)fail()
 if(active)check(active)
 }
 function verify(rec){
 if(!rec||rec.until<=Date.now()||get(rec.slot)!==rec.raw)fail()
 }
 function params(rec,iv){
 return {name:'AES-GCM',iv,additionalData:enc.encode(JSON.stringify([rec.slot,rec.binding,rec.until]))}
 }
 async function write(rec,data,version,allowed){
 const iv=crypto.getRandomValues(new Uint8Array(12))
 const cipher=await crypto.subtle.encrypt(params(rec,iv),rec.key,enc.encode(JSON.stringify(data)))
 const next=JSON.stringify({binding:rec.binding,until:rec.until,iv:hex(iv),cipher:hex(new Uint8Array(cipher))})
 await navigator.locks.request(prefix+rec.slot,()=>{
 guard(version)
 verify(rec)
 if(!allowed())fail()
 localStorage.setItem(prefix+rec.slot,next)
 rec.raw=next
 rec.data=data
 })
 }
 async function decrypt(name,version){
 const secret=el('secret').value.trim()
 el('secret').value=''
 if(!/^[a-f0-9]{96}$/.test(secret))fail()
 const slot=secret.slice(0,32)
 if(active&&slot!==active.slot)fail()
 const raw=get(slot)
 if(!raw)fail()
 const {binding,until,iv,cipher}=parse(raw)
 const rec={slot,raw,binding,until,key:await keyFor(secret.slice(32))}
 verify(rec)
 const plain=await crypto.subtle.decrypt(params(rec,bytes(iv)),rec.key,bytes(cipher))
 guard(version)
 verify(rec)
 rec.data=JSON.parse(new TextDecoder().decode(plain))
 if(rec.data.name!==name||!name)fail()
 return rec
 }
 function task(id,fn){
 el(id).onclick=async()=>{
 if(busy)return
 busy=true
 const version=epoch
 try{await fn(version)}
 catch(e){
 if(version===epoch)note(e.name==='QuotaExceededError'?'空間不足，未保存':e.name==='Error'?e.message:'無法解鎖或保存，原副本未修改')
 }finally{busy=false}
 }
 }
 function erase(s,binding){
 if(!s?.slot)return
 try{
 const raw=get(s.slot)
 if(raw&&(!binding||parse(raw).binding===binding))localStorage.removeItem(prefix+s.slot)
 }catch{note('無法移除，請清除網站資料')}
 }
 function reconcile(s,list){
 if(!s.slot)return
 try{
 const raw=get(s.slot)
 if(!raw)return
 const rec=parse(raw)

 if(rec.until<=Date.now()||!list.some(row=>row[3]==='friends'&&row[5]===rec.binding))erase(s)
 }catch{el('vault').hidden=true}
 }
 function init(){
 task('saveCopy',async version=>{
 const s=active,v=s.view
 if(get(s.slot))throw Error('已有副本，請先恢復或清除')
 if(v.sending||el('body').disabled)throw Error('請稍後再試')
 const binding=await api(s,'binding',{room:v.id})
 guard(version)
 if(!valid(s,v)||s.view!==v)fail()
 const rawKey=random(32)
 const rec={slot:s.slot,raw:null,binding,until:Date.now()+86400000,key:await keyFor(rawKey)}
 v.binding=binding
 await write(rec,{name:s.me,room:v.id,peer:el('peer').textContent,rows:v.rows.slice(-50),draft:v.draft,queue:v.queue.slice()},version,()=>valid(s,v)&&s.view===v)
 guard(version)
 if(!valid(s,v)||s.view!==v)fail()
 el('issuedKey').value=s.slot+rawKey
 el('issued').hidden=false
 note('已保存這一刻的副本。後續線上變更不會自動更新。')
 })
 el('dismiss').onclick=()=>{el('issuedKey').value='';el('issued').hidden=true}
 task('unlock',async version=>{
 if(active)fail()
 const rec=await decrypt(el('name').value.trim().toLowerCase(),version)
 guard(version)
 verify(rec)
 if(active)fail()
 lock()
 channel.postMessage('offline')
 opened=rec
 el('auth').hidden=true
 el('reader').hidden=false
 show()
 const d=rec.data
 el('offlineTitle').textContent=d.name+' · '+d.peer+'（離線）'
 for(const [,sender,text] of d.rows){
 const p=document.createElement('p')
 p.textContent=sender+'：'+text
 el('history').append(p)
 }
 el('edit').value=d.draft
 el('pendingCount').textContent='待傳 '+d.queue.length
 note('離線副本 · 鎖定後請重新登入並解鎖原對話才能傳送')
 timeout=setTimeout(()=>lock('已自動鎖定'),Math.min(300000,rec.until-Date.now()))
 })
 for(const id of ['saveDraft','enqueue'])task(id,async version=>{
 const rec=opened
 verify(rec)
 const data={...rec.data,draft:el('edit').value}
 if(id==='enqueue'){
 if(!data.draft.trim())throw Error('請輸入訊息')
 data.queue=[...data.queue,{room:data.room,body:data.draft.trim(),token:random(16)}]
 data.draft=''
 }
 el('edit').disabled=true
 try{await write(rec,data,version,()=>opened===rec)}finally{el('edit').disabled=false}
 guard(version)
 el('edit').value=data.draft
 el('pendingCount').textContent='待傳 '+data.queue.length
 note(id==='saveDraft'?'草稿已保存':'已加入待傳')
 })
 el('seal').onclick=()=>lock()
 el('wipe').onclick=()=>{
 if(opened&&confirm('刪除此副本及待傳內容？')){
 verify(opened)
 localStorage.removeItem(prefix+opened.slot)
 lock('已清除')
 }
 }
 el('erase').onclick=()=>{
 if(active&&confirm('清除這個帳號的離線副本、草稿及待傳內容？')){
 erase(active)
 reset()
 note('已清除')
 }
 }
 task('restore',async version=>{
 const s=active,v=s.view
 const rec=await decrypt(s.me,version)
 const data=rec.data
 if(data.room!==v.id||data.peer!==el('peer').textContent||data.queue.some(q=>q.room!==v.id))fail()
 const binding=await api(s,'binding',{room:v.id})
 guard(version)
 verify(rec)
 if(!valid(s,v)||s.view!==v||binding!==rec.binding||el('body').disabled)fail()
 if(v.draft||v.queue.length||v.sending)throw Error('請先處理目前的草稿或待傳內容')
 if(!confirm('恢復草稿，並傳送 '+data.queue.length+' 則待傳訊息？'))return
 guard(version)
 verify(rec)
 v.binding=binding
 v.draft=el('body').value=data.draft
 v.queue.push(...data.queue)
 badge(s,v)
 note('已恢復，副本保留至清除或到期。重複傳送會去重。')
 await flush(s,v)
 })
 addEventListener('storage',e=>{
 if(opened&&(!e.key||e.key===prefix+opened.slot))lock('副本已變更')
 })
 addEventListener('visibilitychange',()=>{
 if(document.hidden&&(opened||!el('issued').hidden))lock('離線資料已鎖定')
 })
 if(!crypto.subtle||!navigator.locks||!navigator.serviceWorker||!AbortSignal.any)return
 try{
 for(const key of Object.keys(localStorage)){
 if(key.startsWith(prefix)&&parse(localStorage.getItem(key)).until<=Date.now())localStorage.removeItem(key)
 }
 navigator.serviceWorker.register('/shell.js').then(()=>navigator.serviceWorker.ready).then(()=>{
 ready=true
 show()
 }).catch(()=>note('離線功能不可用'))
 }catch{note('離線功能不可用')}
 }
 return {init,reset,erase,reconcile}
})()
