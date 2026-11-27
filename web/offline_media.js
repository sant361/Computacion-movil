const mediaReady = (async () => {
  if (!('serviceWorker' in navigator)) return false;
  const registration = navigator.serviceWorker.register('/offline_worker.js');
  if (navigator.serviceWorker.controller?.scriptURL.endsWith('/offline_worker.js')) {
    registration.catch(() => {});
    return true;
  }
  await registration;
  await navigator.serviceWorker.ready;
  if (!navigator.serviceWorker.controller) await new Promise(resolve =>
    navigator.serviceWorker.addEventListener('controllerchange', resolve, {once:true}));
  return true;
})();
const mediaTickets = new Map();
navigator.serviceWorker?.addEventListener('message', e => {
  if (e.data?.ticket && e.ports[0]) e.ports[0].postMessage(mediaTickets.get(e.data.ticket) || null);
});
window.wnMediaIndex = async source => {
  const index = await (await fetch('/media/index.json')).json();
  if (!index[source]) throw Error('Capítulo no disponible');
  return JSON.stringify(index[source]);
};
window.wnMediaOpen = async (metadata,key,scope) => {
  if (!(await mediaReady)) throw Error('Este navegador no admite reproducción segura');
  const info=JSON.parse(metadata);
  // Safari may send native media requests outside the service worker.
  if (/AppleWebKit/.test(navigator.userAgent) && !/Chrome\/|Chromium\//.test(navigator.userAgent)
      && !window.chrome) {
    const secret=await crypto.subtle.importKey('raw', Uint8Array.from(atob(key),c=>c.charCodeAt(0)), 'AES-GCM',false,['decrypt']);
    const cache=await caches.open('capitulos-'+scope);
    const parts=[];
    async function read(n) {
      const url='/media/'+info.id+'/'+n+'.bin';
      const response=await cache.match(url) || await fetch(url);
      if (!response.ok) throw Error('Capítulo no disponible');
      const bytes=await response.arrayBuffer();
      return crypto.subtle.decrypt({name:'AES-GCM',iv:bytes.slice(0,12)},secret,bytes.slice(12));
    }
    for(let i=0,count=Math.ceil(info.size/info.block);i<count;i+=4) {
      parts.push(...await Promise.all(Array.from({length:Math.min(4,count-i)},(_,j)=>read(i+j))));
    }
    return URL.createObjectURL(new Blob(parts,{type:'video/mp4'}));
  }
  const ticket=crypto.randomUUID();
  mediaTickets.set(ticket,{...JSON.parse(metadata),key,scope});
  return location.origin+'/reproducir/'+ticket;
};
window.wnMediaRelease = url => {
  if(url.startsWith('blob:')) URL.revokeObjectURL(url);
  else mediaTickets.delete(new URL(url).pathname.split('/').pop());
};
window.wnMediaReset = () => mediaTickets.clear();
window.wnMediaOffline = () => !navigator.onLine;
window.wnMediaSave = async (metadata,scope) => {
  if (!(await mediaReady)) throw Error('Descargas no disponibles');
  const {id,size,block}=JSON.parse(metadata);
  const cache=await caches.open('capitulos-'+scope);
  async function saveBlock(n) {
    const url='/media/'+id+'/'+n+'.bin';
    if(await cache.match(url)) return;
    const response=await fetch(url);
    if(!response.ok || (await response.clone().arrayBuffer()).byteLength !== Math.min(block,size-n*block)+28)
      throw Error('Descarga incompleta');
    await cache.put(url,response);
  }
  const count=Math.ceil(size/block);
  for(let first=0;first<count;first+=4) {
    await Promise.all(Array.from({length:Math.min(4,count-first)},(_,i)=>saveBlock(first+i)));
  }
};
window.wnMediaRemove = async (metadata,scope) => {
  const {id,size,block}=JSON.parse(metadata);
  const cache=await caches.open('capitulos-'+scope);
  await Promise.all(Array.from({length:Math.ceil(size/block)},(_,n)=>cache.delete('/media/'+id+'/'+n+'.bin')));
};
