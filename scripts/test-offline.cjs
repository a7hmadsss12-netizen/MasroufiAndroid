const fs=require('node:fs'),assert=require('node:assert/strict');
const src=fs.readFileSync('www/app.js','utf8'),end=src.lastIndexOf('/* startup */');
const tail="globalThis.offline={initializeSecureSession,readSnapshot,commitSnapshot,addQueued,flushPending,pendingIds,getRows:()=>rows,getTransfers:()=>transfers,getSession:()=>session,getSnapshot:()=>snapshot,transferDelta};})();";
const store=new Map(),vault=new Map(),remote=new Map();let network=false,loseResponse=false,postCount=0;
const plugin={async get({key}){return vault.has(key)?{found:true,value:vault.get(key)}:{found:false}},async put({key,value}){vault.set(key,value)},async remove({key}){vault.delete(key)}};
const session={user:{id:'test'},access_token:'token',refresh_token:'refresh',expires_at:Date.now()+1000000};
store.set('masroufi.session',JSON.stringify(session));
async function fetchMock(url,opts){if(!network)throw Error('network unavailable');const table=url.includes('wallet_transfers')?'transfer':'transaction';if(opts.method==='POST'){postCount++;const data=JSON.parse(opts.body),key=table+':'+data.id,old=remote.get(key);if(!old)remote.set(key,{...data,created_at:'2026-12-16T00:00:00Z'});if(loseResponse){loseResponse=false;throw Error('network lost after commit')}return {ok:true,text:async()=>JSON.stringify(old?[]:[remote.get(key)])}}const id=decodeURIComponent(url.split('id=eq.')[1].split('&')[0]),row=remote.get(table+':'+id);return {ok:true,text:async()=>JSON.stringify(row?[row]:[])}}
function instance(){const root={},stub={addEventListener(){}};new Function('document','localStorage','window','globalThis','fetch','setTimeout','clearTimeout','AbortController',src.slice(0,end)+tail)({querySelector(){return stub}},{getItem:k=>store.get(k)??null,setItem:(k,v)=>store.set(k,v),removeItem:k=>store.delete(k)},{MASROUFI_CONFIG:{url:'https://example.invalid',key:'test'},Capacitor:{Plugins:{MasroufiSecure:plugin}}},root,fetchMock,()=>0,()=>{},class{constructor(){this.signal={}}abort(){}});return root.offline}
(async()=>{
let t=instance();await t.initializeSecureSession();assert.ok(vault.has('session'));assert.ok(!store.has('masroufi.session'));
await t.commitSnapshot({uid:'test',rows:[],settings:{currency:'USD',name:'test'},plan:{wallets:[{id:'main',name:'main'},{id:'other',name:'other'}]},transfers:[],transferReady:true,pending:[]});
const d={id:'offline-1',user_id:'test',kind:'expense',category:'more',amount:25,currency:'SYP_NEW',entry_date:'2026-12-16',wallet_id:'main',created_at:'2026-12-16T00:00:00Z'};
await t.addQueued('transaction',d);assert.equal(t.pendingIds().size,1);assert.equal(t.getRows().length,1);assert.equal(remote.size,0);
t=instance();await t.initializeSecureSession();await t.readSnapshot();assert.equal(t.pendingIds().size,1);assert.equal(t.getRows()[0].amount,25);assert.equal(t.getRows()[0].currency,'SYP_NEW');
network=true;loseResponse=true;let failed=false;try{await t.flushPending()}catch{failed=true}assert.ok(failed);assert.equal(remote.size,1);assert.equal(t.pendingIds().size,1);
await t.flushPending();assert.equal(postCount,2);assert.equal(remote.size,1);assert.equal(t.pendingIds().size,0);assert.equal(t.getRows().length,1);
network=false;await t.addQueued('transfer',{id:'tr1',user_id:'test',from_wallet:'main',to_wallet:'other',amount:50,currency:'USD',entry_date:'2026-12-16',created_at:'2026-12-16T00:00:00Z'});assert.equal(t.transferDelta('main'),-50);assert.equal(t.transferDelta('other'),50);assert.equal(t.transferDelta('all'),0);
network=true;await t.flushPending();assert.equal(t.pendingIds().size,0);assert.equal(t.getTransfers().length,1);assert.equal(t.getTransfers()[0].currency,'USD');assert.equal(remote.size,2);
console.log('PASS: encrypted-storage interface, offline restart, lost response after commit, deduplicated retry and transfer sync');
})().catch(e=>{console.error(e);process.exitCode=1});
