import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const url=Deno.env.get("SUPABASE_URL")!;
const serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
const json=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:cors});
const norm=(v:unknown)=>{const d=String(v??"").replace(/\D/g,"");return d.length===12&&d.startsWith("91")?d.slice(2):d.length===10?d:""};
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"POST only"},405);
 try{
  const token=(req.headers.get("Authorization")||"").replace(/^Bearer\s+/i,"");
  if(!token)return json({error:"Customer login zaroori hai."},401);
  const {data:{user},error:authError}=await admin.auth.getUser(token);
  if(authError||!user)return json({error:"Session expire ho gaya."},401);
  const body=await req.json();
  const {data:profile,error:profileError}=await admin.from("customer_profiles").select("phone").eq("user_id",user.id).maybeSingle();
  if(profileError)throw profileError;
  const phone=norm(profile?.phone);
  if(!phone)return json({error:"Customer mobile number nahi mila."},404);
  const variants=[phone,"+91"+phone,"91"+phone,"0"+phone];
  if(body.action==="history"){
   const {data,error}=await admin.from("booking_assignments").select("id,reference_code,service_type,tier,service_name,appointment_date,appointment_time,status,booking_amount,customer_phone,visit_type,created_at,therapist_id").in("customer_phone",variants).order("created_at",{ascending:false}).limit(500);
   if(error)throw error;
   const matches=(data||[]).filter((b:any)=>norm(b.customer_phone)===phone);
   const ids=[...new Set(matches.map((b:any)=>b.therapist_id).filter(Boolean))];
   const {data:therapists,error:te}=ids.length?await admin.from("therapists").select("id,display_name,therapist_code,photo_url,experience_years,phone").in("id",ids):{data:[],error:null};
   if(te)throw te;
   const map=new Map((therapists||[]).map((t:any)=>[t.id,t]));
   return json({bookings:matches.map((b:any)=>({...b,therapist:map.get(b.therapist_id)||null}))});
  }
  if(body.action==="detail"){
   const id=String(body.booking_id||"");
   if(!/^[0-9a-f-]{36}$/i.test(id))return json({error:"Valid booking ID required."},400);
   const {data:booking,error}=await admin.from("booking_assignments").select("id,reference_code,service_type,tier,service_name,service_details,appointment_date,appointment_time,status,booking_amount,customer_name,customer_phone,customer_address,visit_type,therapist_id,created_at,job_started_at,job_ended_at,therapist_arrived_at,job_accepted_at,payment_method").eq("id",id).maybeSingle();
   if(error)throw error;
   if(!booking||norm(booking.customer_phone)!==phone)return json({error:"Booking is not linked to this customer account."},404);
   let therapist=null;
   if(booking.therapist_id){const {data:t,error:te}=await admin.from("therapists").select("id,display_name,therapist_code,photo_url,experience_years,gender,phone").eq("id",booking.therapist_id).maybeSingle();if(te)throw te;if(t){const {data:rs,error:re}=await admin.from("therapist_ratings").select("rating,review,created_at,booking_reference").eq("therapist_id",t.id).eq("status","published").order("created_at",{ascending:false});if(re)throw re;const avg=(rs||[]).length?(rs||[]).reduce((s:number,x:any)=>s+Number(x.rating),0)/(rs||[]).length:null;therapist={...t,average_rating:avg===null?null:Math.round(avg*10)/10,rating_count:(rs||[]).length,reviews:(rs||[]).filter((x:any)=>x.review)};}}
   const [{data:rating,error:re},{data:completion,error:ce},{data:start,error:se}]=await Promise.all([admin.from("therapist_ratings").select("rating,review,status,created_at").eq("booking_reference",booking.reference_code).order("created_at",{ascending:false}).limit(1),admin.from("booking_completion_codes").select("completion_code").eq("booking_id",id).maybeSingle(),admin.from("booking_start_codes").select("start_code").eq("booking_id",id).maybeSingle()]);
   if(re)throw re;if(ce)throw ce;if(se)throw se;
   const duration=Array.isArray(booking.service_details)?booking.service_details.reduce((s:number,x:any)=>s+Math.max(0,Number(x?.duration)||0),0):0;
   return json({booking:{...booking,customer_rating:(rating||[])[0]||null,completion_code:completion?.completion_code||null,start_code:start?.start_code||null,service_duration_minutes:duration},therapist});
  }
  return json({error:"Unknown action"},400);
 }catch(e){return json({error:(e as Error).message||"Request failed"},500)}
});