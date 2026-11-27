// Run after flutter build web, before publishing Firebase Hosting.
const fs = require('node:fs/promises');
const path = require('node:path');
const {createHash, randomBytes, createCipheriv} = require('node:crypto');
const {execSync} = require('node:child_process');
const out = 'build/hosting-web';
const block = 1024 * 1024;
async function main() {
  const executable=execSync(process.platform==='win32'?'where.exe firebase.cmd':'which firebase',{encoding:'utf8'}).trim().split(/\r?\n/)[0];
  const roots = [path.join(path.dirname(executable),'node_modules'),path.join(path.dirname(process.execPath),'node_modules'),
    execSync('npm root -g', {encoding:'utf8'}).trim()];
  const root=roots.find(dir=>require('node:fs').existsSync(path.join(dir,'firebase-tools/lib/auth.js')));
  if(!root) throw Error('Instala firebase-tools para preparar los capítulos');
  const cli=path.join(root,'firebase-tools/lib');
  await require(path.join(cli,'requireAuth')).requireAuth(require(path.join(cli,'auth')).getGlobalDefaultAccount());
  const token = await require(path.join(cli,'apiv2')).getAccessToken();
  const headers = {Authorization:'Bearer '+token,'Content-Type':'application/json'};
  const base = 'https://firestore.googleapis.com/v1/projects/streaming-app-e0850/databases/(default)/documents/mediaKeys';
  const manifest = {};
  for (const name of await fs.readdir('assets/cocardo')) {
    if (!name.endsWith('.mp4')) continue;
    const bytes = await fs.readFile(path.join('assets/cocardo',name));
    const id = createHash('sha256').update(bytes).digest('hex');
    let response = await fetch(base+'/'+id,{headers});
    if (response.status===404) {
      response = await fetch(base+'?documentId='+id,{method:'POST',headers,
        body:JSON.stringify({fields:{key:{stringValue:randomBytes(32).toString('base64')}}})});
    }
    if (!response.ok) throw Error('Firebase media key: '+response.status);
    const key = Buffer.from((await response.json()).fields.key.stringValue,'base64');
    const dir = path.join(out,'media',id);
    await fs.mkdir(dir,{recursive:true});
    for (let pos=0; pos<bytes.length; pos+=block) {
      const iv=Buffer.alloc(12);
      iv.writeUInt32BE(pos/block,8);
      const cipher=createCipheriv('aes-256-gcm',key,iv);
      const body=Buffer.concat([iv,cipher.update(bytes.subarray(pos,pos+block)),cipher.final(),cipher.getAuthTag()]);
      await fs.writeFile(path.join(dir,String(pos/block)+'.bin'),body);
    }
    manifest['assets/cocardo/'+name]={id,size:bytes.length,block};
  }
  await fs.writeFile(path.join(out,'media/index.json'),JSON.stringify(manifest));
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
