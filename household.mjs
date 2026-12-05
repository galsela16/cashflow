import {moneyToCents,summarize} from './household-core.mjs';
const $=id=>document.getElementById(id);
const sb=window.supabase.createClient('https://zvrvlogqjzpnojfzbapu.supabase.co','eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Inp2cnZsb2dxanpwbm9qZnpiYXB1Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODIyMjk2MjgsImV4cCI6MjA5NzgwNTYyOH0.2I45YWLkTDLjndmyoNImkPLfqOxJV7TVsff2kAOZHpg');
let user,home,entries=[],busy=false,activeFilter='all';
const form=$('entry'),fmt=n=>new Intl.NumberFormat('he-IL',{style:'currency',currency:'ILS'}).format(n/100);
function message(t){$('message').textContent=t;if($('entry-dialog').open&&t)$('entry-title').textContent=t;}
function el(tag,text){const n=document.createElement(tag);n.textContent=text;return n;}
async function check(p){const r=await p;if(r.error)throw r.error;return r.data;}
async function run(fn){if(busy)return;busy=true;document.querySelectorAll('button').forEach(b=>b.disabled=true);
try{message('');await fn();}catch(e){message('הפעולה לא הושלמה. '+(e.message||'נסו שוב.'));}
finally{busy=false;document.querySelectorAll('button').forEach(b=>b.disabled=false);}}
const dialog=$('entry-dialog');
function openEntry(kind='expense'){form.elements.kind.value=kind;$('entry-title').textContent=kind==='settlement'?'רישום החזר':'תנועה חדשה';fields();dialog.showModal();form.elements.amount.focus();}
$('add-entry').onclick=()=>openEntry();$('settle').onclick=()=>openEntry('settlement');$('close-entry').onclick=()=>dialog.close();
document.querySelectorAll('[data-filter]').forEach(b=>b.onclick=()=>{activeFilter=b.dataset.filter;document.querySelectorAll('[data-filter]').forEach(x=>x.setAttribute('aria-pressed',String(x===b)));render();});
function fields(){
 const f=form.elements;
 if(home?.split_enabled!==true&&f.kind.value==='settlement')f.kind.value='expense';
 const shared=f.scope.value==='shared',expense=f.kind.value==='expense';
 if(f.kind.value==='settlement'){f.scope.value='shared';f.scope.disabled=true;}else f.scope.disabled=false;
 const split=expense&&shared&&!!home?.partner_id&&home?.split_enabled===true;
 if(home?.split_enabled!==true&&f.kind.value==='settlement')f.kind.value='expense';
 const settlementOption=f.kind.querySelector('option[value="settlement"]');settlementOption.hidden=home?.split_enabled!==true;settlementOption.disabled=home?.split_enabled!==true;
 $('split-label').hidden=!split;$('share-label').hidden=!split||f.split.value==='equal';
 if(f.scope.value==='personal'||f.kind.value==='settlement'){f.payer.value=user.id;f.payer.disabled=true;}else f.payer.disabled=false;
}
async function load(){
 const houses=await check(sb.from('cf_households').select('*'));
 home=houses?.[0];$('setup').hidden=!!home;$('home').hidden=!home;
 if(!home) {
   const plan=await check(sb.rpc('cf_current_plan'));
   $('create').hidden=!['basic','pro'].includes(plan);
   if(plan==='free')message('יצירת בית משותף כלולה ב־Basic ב־39 ₪ לחודש וב־Pro. אפשר להצטרף לבית של בן/בת זוג עם מנוי.');
   return;
 }
 const entitled=await check(sb.rpc('cf_can_use_household',{p_home:home.id}));
 if(!entitled){$('home').hidden=true;message('שיתוף הבית דורש מנוי Basic או Pro לאחד מבני הזוג. הנתונים נשמרו.');return;}

 $('home-name').textContent=home.name;
 $('members').textContent=home.partner_id?'שני חשבונות מחוברים לבית':'הבית מוכן. אפשר להתחיל לרשום תנועות ולהזמין שותף/ה.';
 $('invite').hidden=!!home.partner_id||home.owner_id!==user.id;
 $('settle').hidden=!home.partner_id||home.split_enabled!==true;
 if($('split-mode')){$('split-mode').checked=home.split_enabled===true;$('split-mode').disabled=typeof home.split_enabled!=='boolean';}
 if($('split-details'))$('split-details').hidden=home.split_enabled!==true;
 if($('split-status'))$('split-status').textContent=home.split_enabled===true?'חלוקת הוצאות פעילה. יתרות קודמות נכללות בהתחשבנות.':'מנהלים את הכסף יחד, בלי לחשב מי חייב למי.';
 const payer=form.elements.payer,previous=payer.value;payer.replaceChildren();
 for(const [id,name] of [[home.owner_id,'בעל/ת הבית'],[home.partner_id,'בן/בת הזוג']]){
 if(id){const o=el('option',id===user.id?'אני':'בן/בת הזוג');o.value=id;payer.append(o);}}
 payer.value=[home.owner_id,home.partner_id].includes(previous)?previous:user.id;
 const shareName=home.owner_id===user.id?'החלק שלי':'החלק של בן/בת הזוג';form.elements.split.options[1].textContent=shareName+' באחוזים';form.elements.split.options[2].textContent=shareName+' בסכום';$('share-label').firstChild.textContent=shareName+' ';
 // Paginate instead of silently truncating totals at the API row limit.
 entries=[];let offset=0;
 while(true){const rows=await check(sb.from('cf_household_entries').select('*').eq('household_id',home.id).order('created_at').order('id').range(offset,offset+499));
 entries.push(...rows);if(rows.length<500)break;offset+=500;}
 render();fields();
}
function render(){
 const s=summarize(entries,home.owner_id,$('month').value);
 for(const key of ['income','expense','net'])$(key).textContent=fmt(s[key]);
 const credit=home.owner_id===user.id?s.ownerCredit:-s.ownerCredit;
 $('balance').textContent=!home.partner_id?'הזמינו בן/בת זוג כדי להתחיל':credit===0?'הכול מאוזן ✨':credit>0?'מגיע לך '+fmt(credit):'נותר לך להחזיר '+fmt(-credit);
 $('net').style.color=s.net<0?'var(--red)':'var(--green)';
 const list=$('entries');list.replaceChildren();
 const rows=entries.filter(e=>e.occurred_on.startsWith($('month').value)&&(activeFilter==='all'||e.kind===activeFilter)).sort((a,b)=>b.occurred_on.localeCompare(a.occurred_on)||b.created_at.localeCompare(a.created_at));
 if(!rows.length)list.append(el('p','עדיין אין תנועות בחודש הזה.'));
 for(const e of rows){const row=el('div','');row.className='row';const info=el('div','');
 info.append(el('strong',e.description),el('p',e.occurred_on+' · '+({expense:'הוצאה',income:'הכנסה',settlement:'החזר'}[e.kind])+' · '+(e.scope==='shared'?'משותפת':'אישית')+' · '+e.category));
 row.append(info,el('strong',fmt(e.amount_cents)));
 const receipt=el('button','קבלות');receipt.onclick=()=>run(async()=>{const files=await check(sb.storage.from('household-receipts').list(e.id));if(!files.length){message('אין קבלה מצורפת לתנועה זו.');return;}for(const file of files){const signed=await check(sb.storage.from('household-receipts').createSignedUrl(e.id+'/'+file.name,60));const a=el('a','פתיחת קבלה (קישור לדקה)');a.href=signed.signedUrl;a.target='_blank';a.rel='noopener';info.append(a);}});row.append(receipt);
 if(e.created_by===user.id){const b=el('button','מחיקה');b.onclick=()=>{if(confirm('למחוק את התנועה?'))run(async()=>{await check(sb.from('cf_household_entries').delete().eq('id',e.id));await load();});};row.append(b);}list.append(row);}
}
$('create').onsubmit=e=>{e.preventDefault();run(async()=>{await check(sb.rpc('cf_create_home',{home_name:e.target.elements.name.value.trim()}));await load();});};
$('join').onsubmit=e=>{e.preventDefault();run(async()=>{await check(sb.rpc('cf_join_home',{invite_token:e.target.elements.token.value.trim()}));await load();});};
$('invite').onclick=()=>run(async()=>{const code=await check(sb.rpc('cf_invite_partner',{home_id:home.id}));
 $('invite-code').replaceChildren(el('span','הקוד בתוקף ליומיים. שתפו רק עם בן/בת הזוג. יצירת קוד חדש מבטלת את הקודם: '),el('code',code));});
if($('split-mode'))$('split-mode').onchange=e=>{const enabled=e.target.checked;if(busy){e.target.checked=home.split_enabled===true;return;}run(async()=>{try{await check(sb.rpc('cf_set_split_mode',{home_id:home.id,enabled}));await load();message(enabled?'חלוקת הוצאות הופעלה. יתרות קודמות נשמרו.':'עברתם לתקציב משותף ללא התחשבנות.');}catch(error){e.target.checked=home.split_enabled===true;throw error;}});};
 $('refresh').onclick=()=>run(load);$('month').onchange=render;
form.onchange=fields;
form.onsubmit=e=>{e.preventDefault();run(async()=>{
 const f=form.elements,cents=moneyToCents(f.amount.value);let share=cents;
 const file=f.receipt.files[0];if(file&&(file.size>5242880||!['image/jpeg','image/png','image/webp'].includes(file.type)))throw Error('יש לבחור תמונת JPG, PNG או WebP עד 5MB');
 if(f.kind.value==='expense'&&f.scope.value==='shared'&&home.partner_id&&home.split_enabled===true){
 if(f.split.value==='equal')share=Math.floor(cents/2);
 else if(f.split.value==='percent'){const p=Number(f.share.value);if(f.share.value===''||!Number.isFinite(p)||p<0||p>100)throw Error('האחוז חייב להיות בין 0 ל־100');share=Math.round(cents*p/100);}
 else share=(f.share.value.trim()!=='' && Number(f.share.value)===0)?0:moneyToCents(f.share.value);
 if(share>cents)throw Error('החלק לא יכול להיות גדול מהסכום הכולל');}
 if(f.kind.value==='expense'&&f.scope.value==='shared'&&home.split_enabled!==true)share=f.payer.value===home.owner_id?cents:0;
 if(f.kind.value==='settlement'&&home.split_enabled!==true)throw Error('חלוקת הוצאות אינה פעילה בבית הזה');
 if(f.kind.value==='settlement'&&!home.partner_id)throw Error('יש להזמין בן/בת זוג לפני רישום החזר');
 const entryId=await check(sb.rpc('cf_add_home_entry',{home_id:home.id,entry_kind:f.kind.value,entry_scope:f.scope.value,entry_description:f.description.value.trim(),entry_category:f.category.value,cents,payer:f.payer.value,owner_cents:share,entry_date:f.date.value}));
 f.description.value='';f.amount.value='';f.receipt.value='';dialog.close();
 let uploadError=false;if(file){try{await check(sb.storage.from('household-receipts').upload(entryId+'/'+crypto.randomUUID(),file,{contentType:file.type}));}catch{uploadError=true;}}
 await load();message(uploadError?'התנועה נשמרה, אבל העלאת הקבלה נכשלה. אין להזין את התנועה שוב.':'התנועה נשמרה.');});};
const today=new Date(),localDate=new Date(today.getTime()-today.getTimezoneOffset()*60000).toISOString().slice(0,10);
$('month').value=localDate.slice(0,7);form.elements.date.value=localDate;
await run(async()=>{const session=await check(sb.auth.getSession());if(!session.session){$('login').hidden=false;return;}const data=await check(sb.auth.getUser());user=data.user;await load();});
sb.auth.onAuthStateChange((event,session)=>{if(!session){dialog.close();user=null;home=null;entries=[];$('home').hidden=true;$('setup').hidden=true;$('entries').replaceChildren();$('invite-code').replaceChildren();$('login').hidden=false;}});
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&user&&!dialog.open)run(load);});
