const fs=require('node:fs'),assert=require('node:assert/strict');
const src=fs.readFileSync('www/app.js','utf8'),end=src.lastIndexOf('/* startup */');
assert.ok(end>0);
const tail="globalThis.tests={currencyOptions,currencyUnit,validCurrency,currencyChangeWarning,cash,setCurrency(c){settings.currency=c},overlaySnapshot,mergeBackupPlan,buildRecoverySnapshot,validateBackup,transferDelta,seedTransfers(t){transfers=t},debtCard,debtListOpen,toggleDebtList,seedDebts(p){plan=cleanPlan(p)},parseEntryAmount,csvCell,cleanPlan,debtTotals,debtPeople,debtDate,rememberMonth,restoreMonth,stats,archive,setup(){yearView=2026;month='2026-02';rows=[{id:'a',kind:'income',category:'salary',amount:1600,wallet_id:'main',entry_date:'2026-02-01',created_at:'2026-02-01'},{id:'b',kind:'expense',category:'more',amount:167,wallet_id:'main',entry_date:'2026-02-01',created_at:'2026-02-01'},{id:'c',kind:'charity',category:'heart',amount:625,wallet_id:'main',entry_date:'2026-02-01',created_at:'2026-02-01'},{id:'d',kind:'income',category:'salary',amount:100,wallet_id:'second',entry_date:'2026-02-01',created_at:'2026-02-01'}];},getMonth:()=>month,getWallet:()=>activeWallet};})();";
const store=new Map([['masroufi.session',JSON.stringify({user:{id:'test'}})],['masroufi.lastMonth.test',JSON.stringify('2025-11')]]);
const root={},stub={addEventListener(){}};
new Function('document','localStorage','window','globalThis',src.slice(0,end)+tail)({querySelector(){return stub}},{getItem:k=>store.get(k)??null,setItem:(k,v)=>store.set(k,v)},{MASROUFI_CONFIG:{}},root);
const t=root.tests;
assert.equal(t.getMonth(),'2025-11');assert.equal(t.getWallet(),'main');
t.rememberMonth('2024-10');assert.equal(t.restoreMonth(),'2024-10');t.rememberMonth('2024-99');assert.equal(t.getMonth(),'2024-10');
for(const [a,b] of [['١٢٣٫٤٥',123.45],['1,234.50',1234.5],['۱۲۳.۴۵',123.45]])assert.equal(t.parseEntryAmount(a),b);
for(const a of ['','0','-4','1.234','Infinity'])assert.ok(Number.isNaN(t.parseEntryAmount(a)));
assert.equal(t.csvCell('=SUM(A1)'),'"\'=SUM(A1)"');assert.equal(t.csvCell('  +1'),'"\'  +1"');assert.equal(t.csvCell('a"b'),'"a""b"');assert.equal(t.csvCell(-25),'"-25"');
assert.equal(t.debtDate('2026-02-30'),'');assert.equal(t.debtDate('2024-02-29'),'2024-02-29');
const p=t.cleanPlan({debts:[{id:'1',name:'أحمد',amount:1000,direction:'lent',payments:[{id:'1',date:'2026-01-01',amount:300}]},{id:'2',name:'أحمد',amount:200,direction:'lent',paid:50},{id:'3',name:'ب',amount:100,direction:'owe',paid:100}]});
assert.equal(t.debtTotals(p.debts).lent,850);assert.equal(t.debtTotals(p.debts).owe,0);assert.equal(t.debtPeople(p.debts)[0].total,1200);assert.equal(p.debts[1].payments[0].date,'');
t.setup();assert.equal(t.stats().net,808);assert.equal(t.stats().balance,808);assert.ok(t.archive().includes('908 USD'));t.rememberMonth('2024-01');assert.equal(t.stats().balance,808);assert.equal(t.stats().net,0);
console.log('PASS: wallet scope, month persistence, amount/date validation, CSV escaping, debt history and monthly/cumulative balances');

t.seedDebts({debts:[{id:'test',name:'اسم اختباري',amount:500,direction:'lent',paid:0}]});
assert.equal(t.debtListOpen(),true);assert.ok(t.debtCard().includes('اسم اختباري'));assert.equal(t.toggleDebtList(),false);assert.equal(t.debtListOpen(),false);assert.ok(!t.debtCard().includes('اسم اختباري'));assert.ok(t.debtCard().includes('500 USD'));assert.ok(t.debtCard().includes('عرض وإدارة الديون'));assert.equal(t.toggleDebtList(),true);assert.ok(t.debtCard().includes('اسم اختباري'));
console.log('PASS: debt list visibility, saved state and unchanged totals');

t.seedTransfers([{id:'transfer',from_wallet:'main',to_wallet:'second',amount:50,entry_date:'2026-02-01'}]);assert.equal(t.transferDelta('main'),-50);assert.equal(t.transferDelta('second'),50);assert.equal(t.transferDelta('all'),0);t.rememberMonth('2026-02');assert.equal(t.stats().balance,758);assert.equal(t.stats().net,808);console.log('PASS: transfers change wallet balances but not income/expenses/net');

const uid='test',id='12345678-1234-1234-1234-123456789abc',bk={format:'masroufi-recovery',version:1,uid,settings:{name:'test',currency:'USD'},plan:{debts:[{id:'d1',name:'أحمد',amount:100,paid:20,direction:'lent'}]},rows:[{id,user_id:uid,kind:'expense',category:'more',amount:30,entry_date:'2026-02-01',note:'',created_at:'2026-02-01T00:00:00Z'}],transfers:[]};
const verified=t.validateBackup(bk,uid);const restored=t.buildRecoverySnapshot(null,verified);
assert.equal(restored.pending.length,1);assert.equal(restored.plan.debts.length,1);assert.equal(t.buildRecoverySnapshot(restored,verified).pending.length,1);
const current={debts:[{id:'d1',name:'أحمد',amount:100,paid:50,direction:'lent'}]};assert.equal(t.mergeBackupPlan(current,verified.plan).debts[0].paid,50);
let rejected=false;try{t.validateBackup(bk,'wrong')}catch{rejected=true}assert.ok(rejected);
console.log('PASS: backup validation, non-destructive recovery, preserved current debt payments, duplicate prevention');

const newer={...restored,pending:[],rows:[{...verified.rows[0],amount:45}]};assert.equal(t.buildRecoverySnapshot(newer,verified).pending[0].data.amount,45);

const state={rows:[{id:'a',amount:30}],transfers:[],settings:{currency:'USD',name:'A'},plan:{},pending:[{kind:'transaction',data:{id:'b',amount:10}},{kind:'edit',data:{id:'a',after:{amount:50}}},{kind:'edit',data:{id:'b',after:{amount:20}}},{kind:'delete',data:{id:'a'}},{kind:'profile',data:{after:{name:'B',finance_plan:{debts:[{id:'d',name:'دين',amount:20,direction:'owe'}]}}}}]};
let view=t.overlaySnapshot(state);assert.equal(view.rows.length,1);assert.equal(view.rows[0].id,'b');assert.equal(view.rows[0].amount,20);assert.equal(view.settings.name,'B');assert.equal(view.plan.debts.length,1);
console.log('PASS: offline add, edit, delete and profile overlay in operation order');

assert.ok(t.validCurrency('SYP_NEW'));assert.ok(t.validCurrency('SYP'));assert.ok(!t.validCurrency('UNKNOWN'));assert.ok(!t.validCurrency('toString'));
assert.ok(t.currencyOptions('SYP_NEW').includes('value="SYP_NEW" selected>الليرة السورية الجديدة'));
assert.ok(t.currencyOptions('SYP').includes('value="SYP" selected>الليرة السورية القديمة'));
assert.equal(t.currencyChangeWarning('SYP','SYP',true),'');assert.equal(t.currencyChangeWarning('SYP','SYP_NEW',false),'');
assert.ok(t.currencyChangeWarning('SYP','SYP_NEW',true).includes('دون تحويل الأرقام'));
t.setCurrency('SYP');assert.equal(t.cash(123.45),'123.45 ل.س قديمة');
t.setCurrency('SYP_NEW');assert.equal(t.cash(123.45),'123.45 ل.س جديدة');
assert.equal(t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP_NEW'}},uid).settings.currency,'SYP_NEW');
assert.equal(t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP'}},uid).settings.currency,'SYP');
assert.throws(()=>t.validateBackup({...bk,settings:{...bk.settings,currency:'UNKNOWN'}},uid));
assert.equal(t.buildRecoverySnapshot(null,t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP_NEW'}},uid)).settings.currency,'SYP_NEW');
assert.equal(t.overlaySnapshot({...state,pending:[{kind:'profile',data:{after:{currency:'SYP_NEW'}}}]}).settings.currency,'SYP_NEW');
assert.equal(t.overlaySnapshot({...state,pending:[{kind:'profile',data:{after:{currency:'SYP_NEW'}}}]}).rows[0].amount,30);
console.log('PASS: old/new Syrian pound labels, explicit warning, encrypted recovery currency and offline settings without changing amounts');
