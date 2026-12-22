const $=id=>document.getElementById(id)
const note=text=>document.querySelector('output').textContent=text
const channel=new BroadcastChannel('gg-session')
let me='',csrf='',room=0,generation=0,contacts='',pending=null
let rows=[],loading=false
function closeChat(){
 generation++
 room=0
 rows=[]
 pending=null
 $('body').value=''
 $('peer').textContent=''
 $('log').replaceChildren()
 $('chat').hidden=true
 $('home').hidden=!me
}
function clear(){
 me=csrf=contacts=''
 closeChat()
 $('contacts').replaceChildren()
 $('code').value=$('friend').value=$('password').value=$('name').value=''
 $('title').textContent=''
 $('logout').hidden=true
 $('auth').hidden=false
 note('')
}
channel.onmessage=clear
onpagehide=clear
onpageshow=e=>{if(e.persisted)location.reload()}
async function api(path,data={}){
 const key=csrf
 const response=await fetch('/'+path,{method:'POST',headers:{'Content-Type':'application/json','X-Session':key},body:JSON.stringify(data),signal:AbortSignal.timeout(8000)})
 const result=await response.json()
 if(path!=='logout'&&key!==csrf)throw Error('工作階段已變更')
 if(!response.ok){
 if(key&&response.status===401)clear()
 if(key&&response.status===403){
 closeChat()
 if(room===0&&path==='contacts')clear()
 }
 throw Error(result)
 }
 return result
}
function report(e){note(e instanceof TypeError?'連線失敗，請稍後重試':e.message)}
async function start(){
 const [name,key,code]=await api('me')
 me=name
 csrf=key
 $('title').textContent='你好，'+me
 $('code').value=code
 $('auth').hidden=true
 $('logout').hidden=$('home').hidden=false
 note('')
 await refresh()
}
$('login').onsubmit=async e=>{
 e.preventDefault()
 const path=e.submitter?.value||'login'
 const data={name:$('name').value,password:$('password').value}
 $('password').value=''
 try{
 const result=await api(path,data)
 if(path==='register')return note(result)
 channel.postMessage('changed')
 await start()
 }catch(error){report(error)}
}
$('logout').onclick=async()=>{
 $('logout').disabled=true
 try{
 await api('logout')
 clear()
 channel.postMessage('logout')
 }catch(error){note('登出未確認，請恢復連線後再試')}
 finally{$('logout').disabled=false}
}
$('invite').onsubmit=async e=>{
 e.preventDefault()
 try{
 await api('invite',{code:$('friend').value.trim()})
 $('friend').value=''
 note('已處理請求，請等候對方接受。')
 await refresh()
 }catch(e){report(e)}
}
function button(parent,label,fn){
 const b=document.createElement('button')
 b.textContent=label
 b.onclick=()=>Promise.resolve(fn()).catch(report)
 parent.append(b)
 return b
}
function render(list){
 const root=$('contacts')
 root.replaceChildren()
 if(!list.length)root.textContent='把好友碼交給朋友，就能收到邀請。'
 for(const [id,src,dst,state] of list){
 const peer=src===me?dst:src
 const item=document.createElement('article')
 const title=document.createElement('span')
 title.textContent=peer
 item.append(title)
 const action=(label,path)=>button(item,label,async()=>{
 await api(path,{room:id})
 note('')
 await refresh()
 })
 if(state==='friends'){
 button(item,'聊天',async()=>{
 generation++
 room=id
 $('home').hidden=true
 $('chat').hidden=false
 $('peer').textContent=peer
 note('')
 await refresh()
 })
 }else if(state==='blocked'){
 action('解除封鎖','unblock')
 }else if(dst===me){
 action('接受','accept')
 action('拒絕','reject').className='alt'
 }else title.textContent+=' · 等候回覆'
 if(state!=='blocked')action('封鎖','block').className='alt'
 root.append(item)
 }
}
function draw(older=false){
 const log=$('log')
 const offset=log.scrollHeight-log.scrollTop
 log.replaceChildren()
 if(rows.length>=50&&rows[0][0]>1)button(log,'載入更早訊息',()=>refresh(rows[0][0]))
 for(const [,sender,text,stamp] of rows){
 const p=document.createElement('p')
 p.textContent=text
 if(sender===me)p.className='mine'
 const t=document.createElement('time')
 t.textContent=new Date(stamp*1000).toLocaleString('zh-TW')
 p.append(t)
 log.append(p)
 }
 log.scrollTop=log.scrollHeight-(older?offset:0)
}
async function refresh(before=0){
 if(!me)return
 const version=generation
 if(!room){
 const list=await api('contacts')
 if(version!==generation)return
 if(JSON.stringify(list)!==contacts){contacts=JSON.stringify(list);render(list)}
 return
 }
 const page=await api('sync',{room,before})
 if(version!==generation)return
 if(before){
 if(!page.length)return note('已到最早訊息')
 if(rows[0]?.[0]!==before)return
 rows=page.reverse().concat(rows)
 }else{
 if(page[0]?.[0]===rows.at(-1)?.[0])return
 if(page.length&&rows.length&&page[0][0]<rows.at(-1)[0])return
 const last=rows.at(-1)?.[0]
 if(last&&!page.some(m=>m[0]===last))rows=[]
 rows.push(...page.reverse().filter(m=>!last||!rows.length||m[0]>last))
 }
 draw(Boolean(before))
}
$('back').onclick=()=>{closeChat();note('');refresh().catch(report)}
$('send').onsubmit=async e=>{
 e.preventDefault()
 const body=$('body').value.trim()
 if(!body||!room)return
 const version=generation
 if(!pending||pending.body!==body)pending={body,room,token:crypto.randomUUID().replaceAll('-','')}
 try{
 await api('send',pending)
 if(version!==generation)return
 pending=null
 if($('body').value.trim()===body)$('body').value=''
 note('')
 await refresh()
 }catch(e){report(e)}
}
setInterval(async()=>{
 if(loading||document.hidden||!me)return
 loading=true
 try{await refresh()}catch(e){report(e)}finally{loading=false}
},1500)
start().catch(()=>clear())
