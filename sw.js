// Cache the UI only. No chat responses enter Cache Storage.
const cacheName='goodgood-shell-v1'
self.addEventListener('install',event=>event.waitUntil(
 caches.open(cacheName).then(cache=>cache.add('/'))
))
self.addEventListener('fetch',event=>{
 const req=event.request
 if(req.mode!=='navigate'||new URL(req.url).pathname!=='/')return
 event.respondWith((async()=>{
 const cache=await caches.open(cacheName)
 try{
 const res=await fetch(req)
 if(res.ok)await cache.put('/',res.clone())
 return res
 }catch{return cache.match('/')}
 })())
})
