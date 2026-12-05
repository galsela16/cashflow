import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {PRICES,planForItems,verifySignature} from './supabase/functions/_shared/billing.mjs';
test('only approved single-unit prices grant a plan',()=>{
 assert.equal(planForItems([{price:{id:PRICES.basic},quantity:1}]),'basic');
 assert.equal(planForItems([{price:{id:PRICES.pro},quantity:1}]),'pro');
 for(const items of [[],null,[{price:{id:'fake'},quantity:1}],[{price:{id:PRICES.pro},quantity:0}],[{price:{id:PRICES.basic},quantity:1},{price:{id:PRICES.pro},quantity:1}]])assert.equal(planForItems(items),null);
});
test('signed payload accepted; tampering and expired signatures rejected',async()=>{
 const raw='{"event_type":"subscription.updated"}',ts=1800000000,secret='test-secret';
 const signature=createHmac('sha256',secret).update(`${ts}:${raw}`).digest('hex');
 const header=`ts=${ts};h1=${signature}`;
 assert.equal(await verifySignature(raw,header,secret,ts*1000),true);
 assert.equal(await verifySignature(raw+' ',header,secret,ts*1000),false);
 assert.equal(await verifySignature(raw,header,'wrong',ts*1000),false);
 assert.equal(await verifySignature(raw,header,secret,(ts+301)*1000),false);
 assert.equal(await verifySignature(raw,'ts=no;h1=x',secret,ts*1000),false);
});
