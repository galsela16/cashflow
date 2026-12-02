export function moneyToCents(value) {
 if(!/^\d+(\.\d{1,2})?$/.test(String(value))) throw Error('יש להזין סכום חיובי עם עד שתי ספרות אחרי הנקודה');
 const [whole,fraction='']=String(value).split('.');
 const n=Number(whole)*100+Number(fraction.padEnd(2,'0'));
 if(!Number.isSafeInteger(n)||n<1||n>10000000000) throw Error('סכום לא תקין');
 return n;
}
export function summarize(entries,ownerId,month) {
 let income=0,expense=0,ownerCredit=0;
 for(const e of entries) {
 const n=Number(e.amount_cents);
 if(e.scope==='shared' && e.kind==='expense') ownerCredit+=(e.paid_by===ownerId?n:0)-Number(e.owner_share_cents);
 if(e.scope==='shared' && e.kind==='settlement') ownerCredit+=e.paid_by===ownerId?n:-n;
 if(e.occurred_on.startsWith(month)&&e.kind==='income')income+=n;
 if(e.occurred_on.startsWith(month)&&e.kind==='expense')expense+=n;
 }
 return {income,expense,net:income-expense,ownerCredit};
}