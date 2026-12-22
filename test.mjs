import {DatabaseSync} from 'node:sqlite'
import assert from 'node:assert/strict'
import w from './dist/server/index.js'
const db=new DatabaseSync(':memory:')
const DB={batch:qs=>qs.map(q=>q.run()),prepare(sql){
 const s=db.prepare(sql)
 return {run:()=>s.run(),bind:(...a)=>({run:()=>s.run(...a),first:()=>s.get(...a),raw:()=>s.all(...a).map(Object.values)})}
}}
const post=async(path,who,extra)=>(await w.fetch(new Request('https://example.org/'+path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({who,...extra})}),{DB})).json()
for(let who of [0,1]){
 const cursor=3+who
 for(let n=0;n<2;n++)await post('send',who,{body:'訊息'+who,token:String(who).repeat(32)})
 const [rows]=await post('sync',1-who,{cursor})
 assert.equal(rows.length,1)
 assert.equal(rows[0][2],'訊息'+who)
 assert.equal((await post('read',1-who,{upto:cursor+1}))[1],cursor+1)
}
console.log('PASS Worker SQLite adapter')
for(let i=0;i<105;i++)await post('send',0,{body:'history'+i,token:'a'+String(i).padStart(31,'0')})
const [[page,more,count]]=await post('history',1,{})
assert.deepEqual([page.length,more,count],[50,true,55])
const [[previous]]=await post('history',1,{before:page[0][0]})
assert.equal(previous.at(-1)[0]+1,page[0][0])
console.log('PASS history boundaries')
