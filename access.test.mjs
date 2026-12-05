import {test} from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
const source=readFileSync('app.js','utf8');
const fn=source.slice(source.indexOf('function pageAccess(id)'),source.indexOf('// מסתיר טאבים'));
test('UI routes reflect household and business entitlement boundaries',()=>{
 const ctx=vm.createContext({HIDDEN_PAGES:['accounts','advisor'],ADMIN_ONLY_PAGES:['profitfirst'],effectiveAdmin:()=>false,userPlan:'free',appMode:'home'});
 vm.runInContext(fn,ctx);
 for(const page of ['dashboard','transactions'])assert.equal(ctx.pageAccess(page),'full');
 for(const page of ['goals','ops','equipment','forecast','annualplan'])assert.equal(ctx.pageAccess(page),'blocked');
 ctx.userPlan='basic';assert.equal(ctx.pageAccess('goals'),'full');assert.equal(ctx.pageAccess('annualplan'),'full');assert.equal(ctx.pageAccess('ops'),'blocked');
 ctx.appMode='business';assert.equal(ctx.pageAccess('dashboard'),'blocked');
 ctx.userPlan='pro';assert.equal(ctx.pageAccess('ops'),'full');assert.equal(ctx.pageAccess('annualplan'),'full');
 ctx.userPlan='unavailable';assert.equal(ctx.pageAccess('transactions'),'blocked');
});
