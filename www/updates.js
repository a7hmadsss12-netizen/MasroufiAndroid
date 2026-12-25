(()=>{
'use strict';
const VERSION='1.5.3',REPO='a7hmadsss12-netizen/MasroufiAndroid';
const BASE='https://github.com/'+REPO+'/releases/download/';
const API='https://api.github.com/repos/'+REPO+'/releases/latest';
const dialog=document.getElementById('updatesModal');
let current=null,state='idle',last=0,pending=null;
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function compare(a,b){if(!/^\d+\.\d+\.\d+$/.test(a)||!/^\d+\.\d+\.\d+$/.test(b))return 0;let x=a.split('.').map(Number),y=b.split('.').map(Number);for(let i=0;i<3;i++)if(x[i]!==y[i])return Math.sign(x[i]-y[i]);return 0}
function validate(r){let tag=String(r?.tag_name||''),version=tag.replace(/^v/,'');if(!/^v\d+\.\d+\.\d+$/.test(tag)||r.draft||r.prerelease||compare(version,VERSION)<=0)return null;const url=BASE+tag+'/Masroufi.apk',asset=r.assets?.find(a=>a.name==='Masroufi.apk'&&a.state==='uploaded'&&a.browser_download_url===url&&a.size>0);return asset?{version,url,size:asset.size,notes:String(r.body||'').slice(0,1800),date:String(r.published_at||'').slice(0,10)}:null}
function bell(){return '<button class="iconbtn updates-bell" data-updates="1" aria-label="إشعارات التحديثات"><svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 10h18c0-3-3-3-3-10M10 21h4"/></svg><i class="update-dot" '+(current?'':'hidden')+'></i></button>'}
function paint(){document.querySelectorAll('.update-dot').forEach(e=>e.hidden=!current);if(!dialog.open)return;const r=current;dialog.innerHTML='<div class="modalhead"><h2>تحديثات مصروفي</h2><button type="button" id="closeUpdates" aria-label="إغلاق">×</button></div><div class="form"><div class="update-current"><small>الإصدار المثبت</small><b>V'+VERSION+'</b></div>'+(r?'<div class="notice update-available"><b>تحديث معتمد متوفر</b><h2>V'+esc(r.version)+'</h2><small>'+esc(r.date)+' · '+(r.size/1048576).toFixed(1)+' MB</small><div class="update-notes">'+esc(r.notes||'تحسينات جديدة للتطبيق.')+'</div></div><button class="primary" id="downloadUpdate">تحميل التحديث APK</button><p class="footnote">بعد التنزيل افتح ملف APK واختر تحديث. لا تحذف النسخة الحالية.</p>':state==='checking'?'<p>جاري التحقق من التحديثات…</p>':state==='error'?'<div class="notice">تعذر الاتصال بمصدر التحديثات. حاول مجدداً.</div>':'<div class="empty"><p>لا يوجد تحديث أحدث معتمد حالياً</p></div>')+'<button class="secondary" id="checkUpdates" '+(state==='checking'?'disabled':'')+'>التحقق الآن</button><p id="updateMessage" class="footnote" role="status"></p></div>';
 dialog.querySelector('#closeUpdates').onclick=()=>dialog.close();dialog.querySelector('#checkUpdates').onclick=()=>check(true);
 if(r)dialog.querySelector('#downloadUpdate').onclick=async()=>{const msg=dialog.querySelector('#updateMessage');try{const plugin=window.Capacitor?.Plugins?.AppLauncher;if(plugin){const result=await plugin.openUrl({url:r.url});if(!result.completed)throw Error('تعذر فتح الرابط')}else window.open(r.url,'_blank','noopener');msg.textContent='افتح الملف بعد تنزيله للموافقة على التثبيت.'}catch{msg.textContent='تعذر فتح التنزيل. أعد المحاولة.'}};
}
async function check(force=false){if(pending)return pending;if(!force&&Date.now()-last<120000)return;last=Date.now();state='checking';paint();pending=(async()=>{const c=new AbortController(),timer=setTimeout(()=>c.abort(),12000);try{const res=await fetch(API,{cache:'no-store',signal:c.signal,headers:{Accept:'application/vnd.github+json'}});if(res.status===404){current=null;state='ready'}else{if(!res.ok)throw Error('HTTP '+res.status);current=validate(await res.json());state='ready'}}catch{state='error'}finally{clearTimeout(timer);paint()}})().finally(()=>{pending=null});return pending}
function show(){if(!dialog.open)dialog.showModal();paint();check(true)}
document.addEventListener('click',e=>{if(e.target.closest('[data-updates]'))show()});
document.addEventListener('visibilitychange',()=>{if(!document.hidden)check()});
window.addEventListener('focus',()=>check());
setInterval(()=>{if(!document.hidden)check()},120000);
window.MasroufiUpdates={bell,check,version:VERSION};
})();
