const $=id=>document.getElementById(id)
const note=text=>document.querySelector('output').textContent=text
const channel=new BroadcastChannel('gg-session')
let active=null, epoch=0, expiry
const live=s=>s===active&&s!==null
function lock(message=''){
 epoch++
 clearTimeout(expiry)
 active?.controller.abort()
 active=null
 vault.reset()
 document.body.classList.remove('checking')
 for(const id of ['contacts','log','queue','title','peer'])$(id).replaceChildren()
 for(const el of document.querySelectorAll('input'))el.value=''
 $('body').disabled=true
 $('home').hidden=$('chat').hidden=$('logout').hidden=true
 $('auth').hidden=false
 note(message)
}
channel.onmessage=()=>lock('其他分頁已變更登入，請重新登入')
onpagehide=()=>lock()
onpageshow=e=>{if(e.persisted)lock()}
function expire(){
 vault.erase(active)
 lock('登入已失效，請重新登入')
}
function check(s){
 if(!live(s))throw Error('已取消')
 if(Date.now()>=s.until){
 expire()
 throw Error('已逾期')
 }
}
async function api(s,path,data={}){
 if(s)check(s)
 const current=epoch
 const response=await fetch('/'+path,{
 method:'POST',headers:{'Content-Type':'application/json','X-Session':s?.key||''},
 body:JSON.stringify(data),signal:s?AbortSignal.any([s.controller.signal,AbortSignal.timeout(8000)]):AbortSignal.timeout(8000)
 })
 const raw=await response.text()
 if(current!==epoch)throw Error('已取消')
 if(s)check(s)
 let value
 try{value=JSON.parse(raw)}catch{value='請求失敗'}
 if(!response.ok){
 if(s&&(response.status===401||value==='登入已變更'))expire()
 if(s&&response.status===403&&data.room)drop(s,data.room)
 throw Object.assign(Error(value),{status:response.status})
 }
 return value
}
function report(s,e){
 if(live(s))note(e.status?e.message:'連線中斷，將自動重試')
}
$('login').onsubmit=async e=>{
 e.preventDefault()
 const path=e.submitter?.value||'login'
 const data={name:$('name').value,password:$('password').value}
 $('password').value=''
 vault.reset()
 const version=++epoch
 const started=Date.now()
 try{
 const result=await api(null,path,data)
 if(version!==epoch)return
 if(path==='register')return note(result)
 channel.postMessage('login')
 const [key,seconds]=result
 const s=active={key,until:started+seconds*1000,controller:new AbortController(),rooms:new Map(),view:null}
 expiry=setTimeout(()=>{if(live(s))expire()},s.until-Date.now())
 const [name,,code,slot]=await api(s,'me')
 check(s)
 s.slot=slot
 s.me=name
 vault.reset()
 $('name').value=''
 $('title').textContent='你好，'+name
 $('code').value=code
 $('auth').hidden=true
 $('logout').hidden=$('home').hidden=false
 note('')
 poll(s)
 }catch(error){if(version===epoch)lock(error.status?error.message:'登入失敗，請重試')}
}
$('logout').onclick=async()=>{
 vault.erase(active)
 const key=active?.key
 lock('已鎖定，正在撤銷登入')
 channel.postMessage('logout')
 const version=epoch
 try{
 const response=await fetch('/logout',{method:'POST',headers:{'Content-Type':'application/json','X-Session':key},body:'{}',signal:AbortSignal.timeout(5000)})
 if(!response.ok&&response.status!==401)throw Error()
 if(version===epoch)note('已登出')
 }catch{if(version===epoch)note('已在本機鎖定，伺服器撤銷尚未確認')}
}
$('invite').onsubmit=async e=>{
 e.preventDefault()
 const s=active
 try{
 await api(s,'invite',{code:$('friend').value.trim()})
 check(s)
 $('friend').value=''
 note('已處理請求，請等候對方接受。')
 poll(s)
 }catch(e){report(s,e)}
}
function button(parent,label,fn){
 const b=document.createElement('button')
 b.textContent=label
 b.onclick=fn
 parent.append(b)
 return b
}
function home(s){
 s.view=null
 vault.reset()
 $('body').disabled=true
 $('body').value=''
 $('peer').textContent=$('queue').textContent=''
 $('log').replaceChildren()
 $('chat').hidden=true
 $('home').hidden=false
}
function drop(s,id){
 if(!live(s))return
 const binding=s.rooms.get(id)?.binding
 if(binding)vault.erase(s,binding)
 s.rooms.delete(id)
 if(s.view?.id===id){home(s);note('已停止此對話，請確認好友狀態')}
}
const valid=(s,v)=>live(s)&&s.rooms.get(v.id)===v
function render(s,list){
 vault.reconcile(s,list)
 for(const id of s.rooms.keys()){
 if(!list.some(row=>row[0]===id&&row[3]==='friends'))drop(s,id)
 }
 if(s.contacts===JSON.stringify(list))return
 s.contacts=JSON.stringify(list)
 const root=$('contacts')
 root.replaceChildren()
 if(!list.length)root.textContent='把好友碼交給朋友，就能收到邀請。'
 for(const [id,src,dst,state,count,binding] of list){
 const peer=src===s.me?dst:src
 const item=document.createElement('article')
 const title=document.createElement('span')
 title.textContent=peer+(count?' · 未讀 '+count:'')
 item.append(title)
 const action=(label,path)=>button(item,label,async()=>{
 if(!live(s))return
 if(path==='block')drop(s,id)
 try{await api(s,path,{room:id});check(s);note('');poll(s)}catch(e){report(s,e)}
 })
 if(state==='friends'){
 button(item,'聊天',async()=>{
 if(!live(s))return
 const v=s.rooms.get(id)||{id,rows:[],draft:'',queue:[],read:0,older:false}
 s.rooms.set(id,v)
 v.binding=binding
 s.view=v
 vault.reset()
 $('home').hidden=true
 $('chat').hidden=false
 $('peer').textContent=peer
 $('body').disabled=true
 note('確認對話權限中…')
 try{
 await api(s,'sync',{room:id,after:v.rows.at(-1)?.[0]||0})
 if(!valid(s,v)||s.view!==v)return
 $('body').value=v.draft
 $('body').disabled=false
 note('')
 draw(s,v,true)
 await sync(s,v)
 }catch(e){if(live(s)&&s.view===v)home(s);report(s,e)}
 })
 }else if(state==='blocked')action('解除封鎖','unblock')
 else if(dst===s.me){
 action('接受','accept')
 action('拒絕','reject').className='alt'
 }else title.textContent+=' · 等候回覆'
 if(state!=='blocked')action('封鎖','block').className='alt'
 root.append(item)
 }
}
function badge(s,v){
 if(valid(s,v)&&s.view===v)$('queue').textContent=[
 v.queue.length?'待傳 '+v.queue.length:'',
 v.failed?'未送出 '+v.failed+' 則，請重新輸入':''
 ].filter(Boolean).join(' · ')
}
function draw(s,v,bottom=false,prepend=false){
 if(!valid(s,v)||s.view!==v||$('body').disabled)return
 const log=$('log')
 const offset=log.scrollHeight-log.scrollTop
 const top=log.scrollTop
 log.replaceChildren()
 if(v.older)button(log,'載入更早訊息',()=>sync(s,v,true).catch(e=>report(s,e)))
 for(const [,sender,text,stamp] of v.rows){
 const p=document.createElement('p')
 p.textContent=text
 if(sender===s.me)p.className='mine'
 const t=document.createElement('time')
 t.textContent=new Date(stamp*1000).toLocaleString('zh-TW')
 p.append(t)
 log.append(p)
 }
 log.scrollTop=prepend?log.scrollHeight-offset:bottom||offset-log.clientHeight<40?log.scrollHeight:top
 badge(s,v)
}
async function mark(s,v){
 if(!valid(s,v)||s.view!==v||document.hidden||document.body.classList.contains('checking')||$('body').disabled||v.marking)return
 const log=$('log'),upto=v.rows.at(-1)?.[0]
 if(!upto||upto<=v.read||log.scrollHeight-log.scrollTop-log.clientHeight>30)return
 v.marking=true
 try{await api(s,'read',{room:v.id,upto});v.read=upto}finally{v.marking=false}
}
$('log').onscroll=()=>{
 const s=active,v=s?.view
 if(v)mark(s,v).catch(e=>report(s,e))
}
async function sync(s,v,older=false){
 if(!valid(s,v)||v.syncing||$('body').disabled)return
 v.syncing=true
 try{
 for(;;){
 const cursor=v.rows.at(-1)?.[0]
 const data=older?{before:v.rows[0][0]}:{after:cursor||0}
 const page=await api(s,'sync',{room:v.id,...data})
 if(!valid(s,v)||s.view!==v)return
 if(older||!cursor){
 v.older=page.length===50
 v.rows.unshift(...page.reverse())
 }else v.rows.push(...page)
 if(page.length||older)draw(s,v,!cursor,older)
 if(older||!cursor||page.length<50)break
 }
 await mark(s,v)
 }finally{v.syncing=false}
}
async function flush(s,v){
 if(!valid(s,v)||v.sending||!v.queue.length||Date.now()<v.retryAt)return
 v.sending=true
 try{
 while(valid(s,v)&&v.queue.length){
 const item=v.queue[0]
 try{
 await api(s,'send',item)
 if(!valid(s,v))return
 v.attempt=0
 }catch(e){
 if(!valid(s,v))return
 if(!e.status||e.status>=500||[408,429].includes(e.status)){
 v.attempt=Math.min(5,(v.attempt||0)+1)
 v.retryAt=Date.now()+1000*2**(v.attempt-1)
 report(s,e)
 return
 }
 v.failed=(v.failed||0)+1
 }
 v.queue.shift()
 badge(s,v)
 }
 if(valid(s,v)&&s.view===v)await sync(s,v)
 }finally{v.sending=false}
}
async function poll(s){
 if(!live(s)||!s.me||s.busy||document.hidden)return
 const resume=s.resume
 s.busy=true
 try{
 const list=await api(s,'contacts')
 check(s)
 render(s,list)
 if(!document.hidden&&resume===s.resume)document.body.classList.remove('checking')
 if(document.querySelector('output').textContent.startsWith('連線中斷'))note('')
 for(const v of s.rooms.values())await flush(s,v)
 if(s.view)await sync(s,s.view)
 }catch(e){report(s,e)}finally{s.busy=false}
}
$('back').onclick=()=>{if(active){home(active);note('');poll(active)}}
$('body').oninput=()=>{if(active?.view)active.view.draft=$('body').value}
$('send').onsubmit=e=>{
 e.preventDefault()
 const s=active,v=s?.view,body=$('body').value.trim()
 if(!v||!body||$('body').disabled)return
 try{check(s)}catch{return}
 v.queue.push({room:v.id,body,token:crypto.randomUUID().replaceAll('-','')})
 v.draft=$('body').value=''
 badge(s,v)
 flush(s,v).catch(e=>report(s,e))
}
document.onvisibilitychange=()=>{
 if(!active)return
 active.resume=(active.resume||0)+1
 if(document.hidden){
 document.body.classList.add('checking')
 }else{
 poll(active)
 }
}
ononline=()=>poll(active)
setInterval(()=>poll(active),1500)
lock()
vault.init()
