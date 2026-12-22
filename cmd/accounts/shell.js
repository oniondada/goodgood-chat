// Only the application shell is available without a network connection.
const cacheName='accounts-shell-1'
const paths=['/','/account.js','/offline.js']
self.addEventListener('install',e=>e.waitUntil(
 caches.open(cacheName).then(c=>c.addAll(paths))
))
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()))
self.addEventListener('fetch',e=>{
 const url=new URL(e.request.url)
 if(e.request.method!=='GET'||url.origin!==location.origin||url.search||!paths.includes(url.pathname))return
 e.respondWith(caches.open(cacheName).then(async c=>(await c.match(url.pathname))||fetch(e.request)))
})
