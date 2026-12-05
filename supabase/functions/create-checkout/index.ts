import {admin,headers,json,paddle} from '../_shared/server.ts';
import {PRICES} from '../_shared/billing.mjs';
Deno.serve(async req => {
 if(req.method==='OPTIONS')return new Response(null,{headers});
 if(req.method!=='POST')return json({error:'Method not allowed'},405);
 try {
  const clientToken=Deno.env.get('PADDLE_CLIENT_TOKEN'); if(!clientToken)throw Error('Billing not configured');
  const db=admin(),token=req.headers.get('authorization')?.replace(/^Bearer /i,'');
  if(!token)return json({error:'Sign in required'},401);
  const {data:auth,error:authError}=await db.auth.getUser(token);
  if(authError||!auth.user)return json({error:'Sign in required'},401);
  const {plan}=await req.json();if(!Object.hasOwn(PRICES,plan))return json({error:'Invalid plan'},400);
  const {data:legacy,error:legacyError}=await db.from('subscriptions').select('lifetime_free,paddle_subscription_id,status').eq('user_id',auth.user.id).maybeSingle();
  const {data:existing,error:billingError}=await db.from('cf_billing_state').select('status').eq('user_id',auth.user.id).maybeSingle();
  if(legacyError||billingError)throw Error('Cannot verify existing subscription');
  if(legacy?.lifetime_free)return json({error:'Permanent Pro access already included'},409);
  if((existing && ['active','trialing','past_due','paused'].includes(existing.status)) || (!existing && legacy?.paddle_subscription_id && legacy.status==='active'))return json({error:'Manage your existing subscription before purchasing another'},409);
  // Atomic reservation prevents double-clicks or concurrent tabs creating two checkouts.
  const {data:reservation,error:reserveError}=await db.rpc('cf_reserve_checkout',{p_user:auth.user.id,p_plan:plan});
  if(reserveError)return json({error:'A checkout is already being prepared. Try again shortly.'},409);
  if(reservation.transaction_id) {
    const previous=await paddle('/transactions/'+reservation.transaction_id);
    if(previous.status==='draft'||previous.status==='ready') {
      if(reservation.plan!==plan)return json({error:'Finish or close the existing checkout first'},409);
      return json({transaction_id:previous.id,client_token:clientToken});
    }
    return json({error:'A previous checkout exists. Contact support to continue.'},409);
  }
  const tx=await paddle('/transactions','POST',{items:[{price_id:PRICES[plan],quantity:1}],collection_mode:'automatic',custom_data:{checkout_ref:reservation.id}});
  const {error:saveError}=await db.from('cf_checkout_sessions').update({transaction_id:tx.id,url:tx.checkout?.url || null}).eq('id',reservation.id);
  if(saveError)throw saveError;
  return json({transaction_id:tx.id,client_token:clientToken});
 } catch {return json({error:'Checkout is unavailable. Please try again later.'},503);}
});
