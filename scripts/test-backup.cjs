const fs=require('node:fs'),assert=require('node:assert/strict'),{webcrypto}=require('node:crypto');
const src=fs.readFileSync('www/app.js','utf8'),end=src.lastIndexOf('/* startup */'),root={},stub={addEventListener(){}};
new Function('document','localStorage','window','globalThis','crypto','btoa','atob','TextEncoder','TextDecoder',src.slice(0,end)+"globalThis.backup={encryptBackup,decryptBackup};})();")({querySelector(){return stub}},{getItem(){return null}},{MASROUFI_CONFIG:{}},root,webcrypto,btoa,atob,TextEncoder,TextDecoder);
(async()=>{
 const data={format:'masroufi-recovery',uid:'test',rows:[{name:'اختبار خاص',amount:450}]},password='test-password-2026';
 const a=await root.backup.encryptBackup(data,password),b=await root.backup.encryptBackup(data,password);
 assert.notEqual(a,b);assert.ok(!a.includes('اختبار خاص'));assert.deepEqual(await root.backup.decryptBackup(a,password),data);
 await assert.rejects(root.backup.decryptBackup(a,'incorrect-password'));
 const modified=JSON.parse(a),cipher=Buffer.from(modified.ciphertext,'base64');cipher[0]^=1;modified.ciphertext=cipher.toString('base64');
 await assert.rejects(root.backup.decryptBackup(JSON.stringify(modified),password));
 console.log('PASS: actual AES-GCM round trip, randomized encryption, wrong password and tamper rejection');
})().catch(e=>{console.error(e);process.exitCode=1});
