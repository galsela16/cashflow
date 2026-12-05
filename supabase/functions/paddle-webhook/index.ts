import {admin,json,paddle} from '../_shared/server.ts';
import {planForItems,verifySignature} from '../_shared/billing.mjs';
Deno.serve(async req=>{
 if(req.method!=='POST')return json({error:'Method not allowed'},405);
 const raw=await req.text();
 if(!await verifySignature(raw,req.headers.get('Paddle-Signature'),Deno.env.get('PADDLE_WEBHOOK_SECRET')))return json({error:'Invalid signature'},401);
 try {
  const event=JSON.parse(raw);
  if(!event.event_type?.startsWith('subscription.'))return json({ok:true});
  if(!/^sub_[a-z0-9]+$/.test(event.data?.id||''))return json({error:'Invalid subscription'},400);
  // Fetch current state: delayed events must not restore an old paid entitlement.
  const sub=await paddle('/subscriptions/'+event.data.id),plan=planForItems(sub.items);
  if(!plan)return json({ok:true,ignored:'Unmapped price'});
  const db=admin();
  const {data:session,error}=await db.from('cf_checkout_sessions').select('id,user_id,transaction_id,plan').eq('id',sub.custom_data?.checkout_ref || '00000000-0000-0000-0000-000000000000').maybeSingle();
  if(error)throw error;
  if(!session?.transaction_id)return json({error:'Checkout binding unavailable'},503);
  // Verify the server-created checkout really produced this subscription.
  const tx=await paddle('/transactions/'+session.transaction_id);
  if(tx.subscription_id!==sub.id || tx.status!=='completed')return json({error:'Payment not confirmed'},503);
  const {error:syncError}=await db.rpc('cf_sync_billing',{p_user:session.user_id,p_subscription:sub.id,p_plan:plan,p_status:sub.status,p_updated:sub.updated_at});
  if(syncError)throw syncError;
  const {error:consumeError}=await db.from('cf_checkout_sessions').update({consumed:true}).eq('id',session.id);
  if(consumeError)throw consumeError;
  return json({ok:true});
 }catch{return json({error:'Retry notification'},503);}
});
