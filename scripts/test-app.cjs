const fs=require('node:fs'),assert=require('node:assert/strict');
const src=fs.readFileSync('www/app.js','utf8'),end=src.lastIndexOf('/* startup */');
assert.ok(end>0);
const tail="globalThis.tests={parseReceiptText,monthlyInsights,visibleTrash,trashPage,syncPanel,currencyOptions,currencyUnit,validCurrency,allowedEntryCurrency,currencyBar,viewCurrency,hasLegacyCurrencyData,cash,currencyField,home,account,planPanel,inlineForm,walletBalance,walletBalances,walletBalanceList,otherWalletBalances,recordCurrency,tx,goalSaved,totalBudget,recentAll,buildTxChange,seedMulti(r,tr=[],p={}){activeCurrency=null;settings.currency='USD';rows=r;transfers=tr;plan=cleanPlan(p);activeWallet='main';month='2026-02'},view(c){activeCurrency=c},setWallet(id){activeWallet=id},setCurrency(c){settings.currency=c},overlaySnapshot,mergeBackupPlan,buildRecoverySnapshot,validateBackup,transferDelta,seedTransfers(t){transfers=t},debtCard,debtListOpen,toggleDebtList,seedDebts(p){plan=cleanPlan(p)},parseEntryAmount,csvCell,cleanPlan,debtTotals,debtPeople,debtDate,rememberMonth,restoreMonth,stats,archive,setup(){yearView=2026;month='2026-02';rows=[{id:'a',kind:'income',category:'salary',amount:1600,wallet_id:'main',entry_date:'2026-02-01',created_at:'2026-02-01'},{id:'b',kind:'expense',category:'more',amount:167,wallet_id:'main',entry_date:'2026-02-01',created_at:'2026-02-01'},{id:'c',kind:'charity',category:'heart',amount:625,wallet_id:'main',entry_date:'2026-02-01',created_at:'2026-02-01'},{id:'d',kind:'income',category:'salary',amount:100,wallet_id:'second',entry_date:'2026-02-01',created_at:'2026-02-01'}];},getMonth:()=>month,getWallet:()=>activeWallet};})();";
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
assert.ok(t.currencyOptions('SYP',true).includes('value="SYP" selected>الليرة السورية القديمة'));
t.setCurrency('SYP');assert.equal(t.cash(123.45,'SYP'),'123.45 ل.س قديمة');
t.setCurrency('SYP_NEW');assert.equal(t.cash(123.45),'123.45 ل.س جديدة');
assert.equal(t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP_NEW'}},uid).settings.currency,'SYP_NEW');
assert.equal(t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP'}},uid).settings.currency,'SYP');
assert.throws(()=>t.validateBackup({...bk,settings:{...bk.settings,currency:'UNKNOWN'}},uid));
assert.equal(t.buildRecoverySnapshot(null,t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP_NEW'}},uid)).settings.currency,'SYP_NEW');
assert.equal(t.overlaySnapshot({...state,pending:[{kind:'profile',data:{after:{currency:'SYP_NEW'}}}]}).settings.currency,'SYP_NEW');
assert.equal(t.overlaySnapshot({...state,pending:[{kind:'profile',data:{after:{currency:'SYP_NEW'}}}]}).rows[0].amount,30);
console.log('PASS: old/new Syrian pound labels, encrypted recovery currency and offline settings without changing amounts');

const txRow=(id,kind,amount,currency,wallet_id='main',category='more')=>({id,kind,amount,currency,wallet_id,category,entry_date:'2026-02-01',created_at:'2026-02-01',note:''});
const mixed=[txRow('usd-in','income',100,'USD'),txRow('syp-in','income',10000,'SYP'),txRow('new-in','income',500,'SYP_NEW'),txRow('usd-out','expense',30,'USD'),txRow('syp-out','expense',2500,'SYP'),txRow('new-out','expense',100,'SYP_NEW'),txRow('second-usd','income',25,'USD','second')];
const transfer={id:'tr',from_wallet:'main',to_wallet:'second',amount:20,currency:'USD',entry_date:'2026-02-01'};
t.seedMulti(mixed,[transfer],{wallets:[{id:'main',name:'main'},{id:'second',name:'second'}],debts:[{id:'dollars',name:'A',amount:100,currency:'USD',direction:'lent'},{id:'syrian',name:'A',amount:200,currency:'SYP_NEW',direction:'lent'}],budgets:{'2026-02':200,'2026-02:SYP_NEW':800}});
assert.deepEqual(t.walletBalances('main'),[{currency:'USD',amount:50},{currency:'SYP',amount:7500},{currency:'SYP_NEW',amount:400}]);
assert.equal(t.walletBalance('second','USD'),45);assert.equal(t.walletBalance('second','SYP_NEW'),0);
assert.equal(t.walletBalance('all','USD'),95);assert.equal(t.walletBalance('all','SYP'),7500);assert.equal(t.walletBalance('all','SYP_NEW'),400);
assert.equal(t.stats('USD').expense,30);assert.equal(t.stats('SYP').expense,2500);assert.equal(t.stats('SYP_NEW').net,400);
assert.equal(t.recentAll().length,6);
assert.ok(t.walletBalanceList('main').includes('7,500 ل.س قديمة'));assert.ok(t.walletBalanceList('main').includes('400 ل.س جديدة'));assert.ok(t.walletBalanceList('main').includes('50 USD'));
assert.ok(t.otherWalletBalances().includes('400 ل.س جديدة'));
assert.equal(t.totalBudget(),200);t.view('SYP_NEW');assert.equal(t.totalBudget(),800);assert.equal(t.stats().net,400);
assert.ok(t.tx(mixed[3]).includes('30 USD'));assert.ok(t.tx(mixed[4]).includes('2,500 ل.س قديمة'));
assert.equal(t.debtPeople(t.cleanPlan({debts:[{id:'u',name:'A',amount:100,currency:'USD',direction:'lent'},{id:'s',name:'A',amount:200,currency:'SYP_NEW',direction:'lent'}]}).debts).length,2);
assert.equal(t.debtTotals(undefined,'USD').lent,100);assert.equal(t.debtTotals(undefined,'SYP_NEW').lent,200);
assert.equal(t.goalSaved({wallet:'main',currency:'USD'}),50);
assert.equal(t.buildTxChange('edit',mixed[3],{currency:'SYP_NEW'}).data.before.currency,'USD');
assert.equal(t.buildTxChange('edit',mixed[3],{currency:'SYP_NEW'}).data.after.currency,'SYP_NEW');
assert.equal(t.buildTxChange('delete',mixed[3]).data.before.currency,'USD');
const legacyBackup=t.validateBackup({...bk,settings:{...bk.settings,currency:'SYP'}},uid);
assert.equal(legacyBackup.rows[0].currency,'SYP');assert.equal(legacyBackup.plan.debts[0].currency,'SYP');
const mixedBackup=t.validateBackup({...bk,version:2,rows:[{...bk.rows[0],currency:'SYP_NEW'}]},uid);
assert.equal(mixedBackup.rows[0].currency,'SYP_NEW');assert.throws(()=>t.validateBackup({...bk,version:2},uid));
assert.equal(t.buildRecoverySnapshot(null,mixedBackup).restorePlan.multi_currency,true);
assert.equal(t.cleanPlan({budgets:{'2026-02':100}},'SYP').budgets['2026-02:SYP'],100);
t.seedMulti([txRow('legacy','income',10,undefined),txRow('tagged','income',20,'SYP_NEW')]);t.setCurrency('SYP');t.view('SYP_NEW');assert.equal(t.walletBalance('main','SYP'),10);assert.equal(t.walletBalance('main','SYP_NEW'),20);
console.log('PASS: independent mixed-currency wallet totals, transfers, monthly views, debt groups, budget, original currency edits, legacy and mixed backups');

t.seedMulti(mixed,[transfer],{wallets:[{id:'main',name:'main'},{id:'second',name:'second'}]});
assert.ok(t.home().includes('400 ل.س جديدة'));assert.ok(t.home().includes('7,500 ل.س قديمة'));
assert.ok(t.planPanel().includes('50 USD'));assert.ok(t.planPanel().includes('45 USD'));
assert.ok(t.currencyField('SYP_NEW').includes('value="SYP_NEW" selected'));
assert.ok(t.inlineForm(mixed[2]).includes('value="SYP_NEW" selected'));
assert.ok(!t.account().includes('select name="currency"'));
console.log('PASS: generated dashboard, wallet cards, currency selector and edit form');

t.seedMulti([txRow('modern','income',500,'SYP_NEW')]);
assert.ok(!t.currencyField().includes('value="SYP"'));
assert.ok(!t.currencyBar().includes('value="SYP"'));
assert.ok(t.currencyField('SYP').includes('value="SYP_NEW" selected'));
assert.ok(!t.allowedEntryCurrency('SYP'));assert.ok(t.allowedEntryCurrency('SYP',true));
t.setCurrency('SYP');assert.equal(t.viewCurrency(),'SYP_NEW');assert.equal(t.walletBalance('main','SYP_NEW'),500);
t.seedMulti([txRow('historic','income',1234,'SYP'),txRow('current','income',12,'SYP_NEW')]);
assert.ok(t.hasLegacyCurrencyData());assert.ok(t.currencyBar().includes('value="SYP"'));
assert.ok(!t.currencyField().includes('value="SYP"'));assert.ok(t.inlineForm(txRow('historic','income',1234,'SYP')).includes('value="SYP" selected'));
assert.equal(t.walletBalance('main','SYP'),1234);assert.equal(t.walletBalance('main','SYP_NEW'),12);
t.seedMulti([]);t.setCurrency('SYP');assert.equal(t.viewCurrency(),'SYP_NEW');assert.deepEqual(t.walletBalances('main'),[{currency:'SYP_NEW',amount:0}]);
console.log('PASS: retired legacy currency hidden from new entries, historical records and backups preserved');

const report=t.monthlyInsights([
 {entry_date:'2026-02-01',kind:'expense',category:'food',amount:40},
 {entry_date:'2026-02-04',kind:'expense',category:'transport',amount:10},
 {entry_date:'2026-02-05',kind:'income',category:'salary',amount:100},
 {entry_date:'2026-02-05',kind:'income',category:'opening',amount:500},
 {entry_date:'2026-02-05',kind:'charity',category:'heart',amount:10},
 {entry_date:'2026-01-05',kind:'expense',category:'food',amount:25}
],'2026-02','2026-02-10');
assert.equal(report.change,100);assert.equal(report.average,5);assert.equal(report.top.amount,40);assert.equal(report.savings,40);
assert.equal(t.monthlyInsights([],'2026-03','2026-02-10').average,null);
assert.deepEqual(t.parseReceiptText('متجر النور\n١٤/٠٢/٢٠٢٦\nالمجموع الفرعي ١٠٠\nالإجمالي ١٢٣٬٤٥٦٫٥٠'),{amount:123456.5,date:'2026-02-14',merchant:'متجر النور'});
assert.deepEqual(t.parseReceiptText('Market name\n2026-02-14\nSubtotal 15.50\nGrand total 17.25'),{amount:17.25,date:'2026-02-14',merchant:'Market name'});
assert.equal(t.parseReceiptText('Tax 10\nSubtotal 100').amount,null);
const row={id:'trash-1',kind:'expense',amount:456,currency:'SYP_NEW',entry_date:'2026-02-10',user_id:'test'};
const trashState={uid:'test',rows:[row],settings:{currency:'USD'},plan:{},trashReady:true,trash:[],transfers:[],pending:[{kind:'trash_transaction',op_id:'delete-1',data:{id:row.id,user_id:'test',deleted_at:new Date().toISOString()}}]};
let trashView=t.overlaySnapshot(trashState);assert.equal(trashView.rows.length,0);assert.equal(trashView.trash[0].payload.amount,456);assert.equal(trashView.trash[0].payload.currency,'SYP_NEW');assert.equal(trashView.trash[0].local_pending,true);
const deleted={...trashView.trash[0],local_pending:false};trashView=t.overlaySnapshot( {...trashState,rows:[],trash:[deleted],pending:[{kind:'restore_transaction',data:{id:row.id,delete_op:'delete-1'}}]});assert.equal(trashView.rows.length,0);assert.equal(trashView.trash[0].restore_pending,true);
assert.equal(t.visibleTrash([{...deleted,deleted_at:'2000-01-01'}]).length,0);
assert.ok(t.account().includes('حالة المزامنة'));assert.ok(t.account().includes('سلة المحذوفات'));
console.log('PASS: monthly insights, Arabic and English receipt parsing, trash overlay, expiry, and status UI');
