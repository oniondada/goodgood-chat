let initialized
async function setup(db){
 const sql=['CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY,sender INTEGER,body TEXT,stamp INTEGER,token TEXT UNIQUE)','CREATE TABLE IF NOT EXISTS seen(person INTEGER PRIMARY KEY,upto INTEGER)','INSERT OR IGNORE INTO seen VALUES(0,0),(1,0)']
 for(const s of sql)await db.prepare(s).run()
 await db.batch([...['週六去淡水騎車嗎？','好啊！幾點集合？','早上九點，捷運站一號出口見 🚲'].map((body,i)=>db.prepare('INSERT OR IGNORE INTO messages VALUES(?,?,?,?,?)').bind(i+1,1-i%2,body,Math.floor(Date.now()/1000)-300+i*60,String(i)))])
}
export default {async fetch(req,{DB:db}){
 const path=new URL(req.url).pathname
 if(req.method==='GET'&&path==='/')return new Response(html,{headers:{'Content-Type':'text/html;charset=utf-8'}})
 const bad=()=>new Response('Invalid',{status:400})
 if(req.method!=='POST'||req.headers.get('content-type')!=='application/json')return bad()
 const {who,body,token,cursor,upto,before=Number.MAX_SAFE_INTEGER}=await req.json().catch(()=>null)||{}
 if(![0,1].includes(who))return bad()
 initialized??=setup(db).catch(e=>{initialized=null;throw e})
 await initialized
 const q=(sql,...args)=>db.prepare(sql).bind(...args)
 const valid=n=>Number.isSafeInteger(n)&&n>=0
 let result=[]
 if(path==='/history'&&valid(before)&&before>0){
 const rows=await q('SELECT * FROM messages WHERE id<? ORDER BY id DESC LIMIT 51',before).raw()
 const page=rows.slice(0,50).reverse()
 const older=rows.length>50
 const unseen=older?(await q('SELECT count(*) AS n FROM messages WHERE sender!=? AND id<? AND id>(SELECT upto FROM seen WHERE person=?)',who,page[0][0],who).first()).n:0
 result=[page,older,unseen]
 }else if(path==='/sync'&&valid(cursor)){
 result=(await q('SELECT * FROM messages WHERE id>? ORDER BY id LIMIT 100',cursor).raw())
 }else if(path==='/send'&&typeof body==='string'&&body.trim()&&body.length<=1000&&typeof token==='string'&&/^[0-9a-f]{32}$/.test(token)){
 await q('INSERT OR IGNORE INTO messages(sender,body,stamp,token) VALUES(?,?,?,?)',who,body.trim(),Math.floor(Date.now()/1000),token).run()
 result=(await q('SELECT * FROM messages WHERE token=?',token).raw())[0]
 }else if(path==='/read'&&valid(upto)){
 await q('UPDATE seen SET upto=max(upto,min(?,(SELECT max(id) FROM messages))) WHERE person=?',upto,who).run()
 }else return bad()
 return Response.json([result,(await q('SELECT upto FROM seen WHERE person=?',who).first()).upto],{headers:{'Cache-Control':'no-store'}})
}}
