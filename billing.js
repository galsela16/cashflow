/* The server authenticates the buyer and selects the Paddle price. */
let checkoutBusy = false;
async function startCheckout(plan) {
  if (checkoutBusy || !['basic','pro'].includes(plan)) return;
  const status = document.getElementById('billing-message');
  if (!currentUser) { status.textContent = 'יש להתחבר לפני בחירת מסלול.'; return; }
  checkoutBusy = true;
  document.querySelectorAll('[data-checkout]').forEach(b => b.disabled = true);
  status.textContent = 'מכין תשלום מאובטח…';
  try {
    const {data, error} = await sb.functions.invoke('create-checkout', {body: {plan}});
    if (error || !data?.transaction_id || !data?.client_token) throw Error('התשלום עדיין אינו זמין. אפשר לנסות שוב מאוחר יותר.');
    if (!window.Paddle) await new Promise((resolve,reject) => {
      const script=document.createElement('script'); script.src='https://cdn.paddle.com/paddle/v2/paddle.js';
      script.onload=resolve; script.onerror=()=>reject(Error('לא ניתן לטעון את התשלום.')); document.head.appendChild(script);
    });
    if (!window.cfPaddleInitialized) {
      window.Paddle.Initialize({token:data.client_token,eventCallback:async event=>{
        if(event.name==='checkout.completed') {
          status.textContent='התשלום התקבל. ממתין לאישור המסלול מהשרת; אפשר לרענן בעוד רגע.';
          await loadSubscription();
        }
      }});
      window.cfPaddleInitialized=true;
    }
    window.Paddle.Checkout.open({transactionId:data.transaction_id,settings:{displayMode:'overlay'}});
    status.textContent='';
  } catch (error) { status.textContent = error.message; }
  finally { checkoutBusy = false; document.querySelectorAll('[data-checkout]').forEach(b => b.disabled = false); }
}
// Returning from checkout never grants access: re-read the server's entitlement.
if (new URLSearchParams(location.search).get('billing') === 'return') {
  sb.auth.getSession().then(async ({data}) => { if (data.session) await loadSubscription(); });
}
