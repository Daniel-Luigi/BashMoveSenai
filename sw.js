const CACHE='bashmove-shell-v1';
const CORE=['./','./index.html','./config.js','./manifest.webmanifest','./logo.webp','./icon-192.png','./icon-512.png'];
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(CORE))));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k!==CACHE).map(k=>caches.delete(k))))));
self.addEventListener('fetch',e=>{
 if(e.request.method!=='GET')return;
 const u=new URL(e.request.url);
 // Não armazenar chamadas externas, autenticação nem dados do Supabase em cache.
 if(u.origin!==self.location.origin)return;
 if(u.pathname.endsWith('/config.js'))return;
 e.respondWith(caches.match(e.request).then(c=>c||fetch(e.request).then(r=>{
  if(r.ok){const copy=r.clone();caches.open(CACHE).then(cache=>cache.put(e.request,copy));}
  return r;
 }).catch(()=>caches.match('./index.html'))));
});
