const shell = 'wnovelas-shell-1';
self.addEventListener('install', e=>e.waitUntil((async()=>{
  const cache=await caches.open(shell);
  await cache.addAll(['/index.html','/offline_media.js','/video_controls.js','/flutter_bootstrap.js']);
  await self.skipWaiting();
})()));
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
async function ticketFor(clientId,ticket) {
  if(!clientId) return null;
  const client=await self.clients.get(clientId);
  if(!client) return null;
  return new Promise(resolve=>{
    const channel=new MessageChannel();
    const done=value=>{clearTimeout(timer);channel.port1.close();resolve(value)};
    const timer=setTimeout(()=>done(null),3000);
    channel.port1.onmessage=e=>done(e.data);
    client.postMessage({ticket},[channel.port2]);
  });
}
async function movie(event,ticket) {
  // Safari may omit clientId for media requests. Only a page holding this
  // random playback ticket can supply the key.
  let info=await ticketFor(event.clientId,ticket);
  if(!info) {
    const windows=await self.clients.matchAll({type:'window'});
    info=(await Promise.all(windows.map(c=>ticketFor(c.id,ticket)))).find(Boolean);
  }
  if(!info) return new Response(null,{status:403});
  const {id,size,block,scope}=info;
  const range=event.request.headers.get('range');
  const match=range && /^bytes=(\d*)-(\d*)$/.exec(range);
  let first=0,last=size-1;
  if(range) {
    if(!match || (!match[1]&&!match[2])) return invalid();
    first=match[1]?Number(match[1]):Math.max(0,size-Number(match[2]));
    if(match[1] && match[2]) last=Math.min(last,Number(match[2]));
    if(first>last || first>=size) return invalid();
  }
  function invalid(){return new Response(null,{status:416,headers:{'Content-Range':'bytes */'+size}})}
  const headers={'Content-Type':'video/mp4','Cache-Control':'no-store','Accept-Ranges':'bytes','Content-Length':String(last-first+1)};
  if(range) headers['Content-Range']='bytes '+first+'-'+last+'/'+size;
  const key=await crypto.subtle.importKey('raw',Uint8Array.from(atob(info.key),c=>c.charCodeAt(0)), 'AES-GCM',false,['decrypt']);
  const cache=await caches.open('capitulos-'+scope);
  let pos=first;
  const body=new ReadableStream({async pull(controller){
    const n=Math.floor(pos/block), url='/media/'+id+'/'+n+'.bin';
    const response=await cache.match(url) || await fetch(url);
    if(!response.ok) throw Error('Capítulo no disponible');
    const encrypted=await response.arrayBuffer();
    const plain=await crypto.subtle.decrypt({name:'AES-GCM',iv:encrypted.slice(0,12)},key,encrypted.slice(12));
    const end=Math.min(last+1,n*block+plain.byteLength);
    controller.enqueue(new Uint8Array(plain,pos-n*block,end-pos));
    pos=end;
    if(pos>last) controller.close();
  }});
  return new Response(event.request.method==='HEAD'?null:body,{status:range?206:200,headers});
}
self.addEventListener('fetch',event=>{
  const r=event.request,u=new URL(r.url);
  if(u.origin===location.origin && u.pathname.startsWith('/reproducir/')){
    event.respondWith(movie(event,u.pathname.split('/').pop()));return;
  }
  if(r.method!=='GET') return;
  const navigation=r.mode==='navigate' && u.origin===location.origin;
  const asset=u.origin===location.origin && (/^\/(assets\/|canvaskit\/|icons\/)/.test(u.pathname) || /^\/(main\.dart\.js|flutter.*\.js|media\/index\.json|offline_media\.js|video_controls\.js|manifest\.json)$/.test(u.pathname));
  const sdk=u.hostname==='www.gstatic.com' && /^\/(firebasejs|flutter-canvaskit)\//.test(u.pathname);
  const font=u.hostname==='fonts.gstatic.com' && u.pathname.startsWith('/s/');
  if(!navigation && !asset && !sdk && !font) return;
  event.respondWith((async()=>{
    const cache=await caches.open(shell);
    const key=navigation?'/index.html':r;
    try {
      const result=await fetch(r);
      if(result.ok || result.type==='opaque') event.waitUntil(cache.put(key,result.clone()).catch(()=>{}));
      return result;
    } catch(error) {return await cache.match(key) || Response.error();}
  })());
});
