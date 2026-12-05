import {createClient} from 'npm:@supabase/supabase-js@2';
export const admin = () => createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
export const headers = {'Access-Control-Allow-Origin':Deno.env.get('APP_ORIGIN') || 'https://cashflowhq.app','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Content-Type':'application/json'};
export const json = (body:unknown,status=200) => new Response(JSON.stringify(body),{status,headers});
export async function paddle(path:string,method='GET',body?:unknown) {
 const key=Deno.env.get('PADDLE_API_KEY'); if(!key)throw Error('Billing not configured');
 const response=await fetch('https://api.paddle.com'+path,{method,headers:{Authorization:`Bearer ${key}`,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{})});
 if(!response.ok)throw Error('Payment provider request failed');
 return (await response.json()).data;
}
