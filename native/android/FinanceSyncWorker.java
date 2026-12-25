package com.masroufi.personal;
import android.content.Context;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import androidx.annotation.NonNull;
import androidx.work.*;
import org.json.*;
import java.net.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.TimeUnit;
import java.util.UUID;

public class FinanceSyncWorker extends Worker {
    static volatile boolean foreground=false;
    static final String WORK="masroufi-finance-sync";
    public FinanceSyncWorker(@NonNull Context context,@NonNull WorkerParameters params){super(context,params);}
    static Constraints network(){return new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build();}
    static void schedule(Context c){
        WorkManager.getInstance(c).enqueueUniqueWork(WORK,ExistingWorkPolicy.KEEP,new OneTimeWorkRequest.Builder(FinanceSyncWorker.class).setConstraints(network()).setBackoffCriteria(BackoffPolicy.EXPONENTIAL,10,TimeUnit.SECONDS).build());
    }
    static void periodic(Context c){
        WorkManager.getInstance(c).enqueueUniquePeriodicWork(WORK+"-periodic",ExistingPeriodicWorkPolicy.KEEP,new PeriodicWorkRequest.Builder(FinanceSyncWorker.class,15,TimeUnit.MINUTES).setConstraints(network()).build());
    }
    @NonNull @Override public Result doWork(){
        if(foreground)return Result.retry();
        try{sync(getApplicationContext(),true);return Result.success();}
        catch(Exception e){return Result.retry();}
    }
    private static final class Client{
        final String url,key;JSONObject session;final Context context;
        Client(Context c,JSONObject s)throws Exception{
            context=c;session=s;
            try(InputStream in=c.getAssets().open("public/config.js")){String source=read(in,16384);int a=source.indexOf('{'),b=source.lastIndexOf('}');JSONObject config=new JSONObject(source.substring(a,b+1));url=config.getString("url").replaceAll("/+$","");key=config.getString("key");if(!url.startsWith("https://")||key.isEmpty())throw new Exception("invalid cloud configuration");}
        }
        Object http(String path,String method,JSONObject body,String prefer,boolean auth)throws Exception{
            HttpURLConnection conn=(HttpURLConnection)new URL(url+path).openConnection();
            try{conn.setConnectTimeout(10000);conn.setReadTimeout(15000);conn.setInstanceFollowRedirects(false);conn.setRequestMethod(method);conn.setRequestProperty("apikey",key);conn.setRequestProperty("Content-Type","application/json");
                if(auth)conn.setRequestProperty("Authorization","Bearer "+session.getString("access_token"));
                if(prefer!=null)conn.setRequestProperty("Prefer",prefer);
                if(body!=null){conn.setDoOutput(true);try(OutputStream out=conn.getOutputStream()){out.write(body.toString().getBytes(StandardCharsets.UTF_8));}}
                int status=conn.getResponseCode();InputStream in=status>=200&&status<300?conn.getInputStream():conn.getErrorStream();String raw="";if(in!=null)try(InputStream close=in){raw=read(close,8*1024*1024);}
                if(status<200||status>=300){String message="تعذر الاتصال بالخادم ("+status+")";try{String code=new JSONObject(raw).optString("code");if("40001".equals(code))message="تعارض في سجل تم تعديله من جهاز آخر؛ التعديلات محفوظة محلياً";else if("PGRST202".equals(code)||"PGRST205".equals(code))message="يلزم تفعيل تحديث قاعدة البيانات";}catch(Exception ignored){}throw new IOException(message);}
                return raw.isEmpty()?JSONObject.NULL:new JSONTokener(raw).nextValue();
            }finally{conn.disconnect();}
        }
        void refresh()throws Exception{
            if(session.optLong("expires_at",0)>System.currentTimeMillis()+60000)return;
            JSONObject body=new JSONObject().put("refresh_token",session.getString("refresh_token"));
            JSONObject result=(JSONObject)http("/auth/v1/token?grant_type=refresh_token","POST",body,null,false);
            JSONObject next=new JSONObject().put("access_token",result.getString("access_token")).put("refresh_token",result.getString("refresh_token")).put("expires_at",System.currentTimeMillis()+result.optLong("expires_in",3600)*1000).put("user",result.optJSONObject("user")==null?session.getJSONObject("user"):result.getJSONObject("user"));
            if(!next.getJSONObject("user").getString("id").equals(session.getJSONObject("user").getString("id")))throw new IOException("الحساب تغير");
            SyncVault.write(context,"session",next.toString());session=next;
        }
        JSONObject insert(String kind,JSONObject data)throws Exception{
            String table="transfer".equals(kind)?"wallet_transfers":"transactions";JSONObject body=new JSONObject(data.toString());body.remove("created_at");
            JSONArray rows=(JSONArray)http("/rest/v1/"+table+"?on_conflict=id","POST",body,"resolution=ignore-duplicates,return=representation",true);
            if(rows.length()==0)rows=(JSONArray)http("/rest/v1/"+table+"?id=eq."+URLEncoder.encode(data.getString("id"),"UTF-8")+"&select=*","GET",null,null,true);
            if(rows.length()!=1)throw new IOException("لم يؤكد الخادم حفظ العملية");JSONObject saved=rows.getJSONObject(0);
            if(!data.getString("id").equals(saved.getString("id"))||!data.getString("user_id").equals(saved.getString("user_id")))throw new IOException("استجابة غير صالحة");
            return saved;
        }
        JSONObject mutate(String kind,JSONObject item)throws Exception{
            JSONObject args=new JSONObject().put("p_op",item.getString("op_id")).put("p_kind",kind).put("p_data",item.getJSONObject("data"));
            Object response=http("/rest/v1/rpc/masroufi_apply_change","POST",args,null,true);
            if(!(response instanceof JSONObject))throw new IOException("استجابة المزامنة غير صالحة");return (JSONObject)response;
        }
    }
    static String read(InputStream in,int limit)throws Exception{ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] buf=new byte[8192];int n;while((n=in.read(buf))!=-1){out.write(buf,0,n);if(out.size()>limit)throw new IOException("response too large");}return out.toString("UTF-8");}
    static void save(Context c,String key,JSONObject state)throws Exception{state.put("_rev",state.optInt("_rev",0)+1);SyncVault.write(c,key,state.toString());}
    static JSONArray replace(JSONArray rows,String id,JSONObject row)throws Exception{
        JSONArray result=new JSONArray();if(rows!=null)for(int i=0;i<rows.length();i++){JSONObject old=rows.getJSONObject(i);if(!id.equals(old.optString("id")))result.put(old);}if(row!=null)result.put(row);return result;
    }
    static JSONArray replaceTrash(JSONArray rows,String id,JSONObject row)throws Exception{
        JSONArray result=new JSONArray();if(rows!=null)for(int i=0;i<rows.length();i++){JSONObject old=rows.getJSONObject(i);if(!id.equals(old.optString("transaction_id")))result.put(old);}if(row!=null)result.put(row);return result;
    }
    static String timestamp(){return new java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",java.util.Locale.US){{setTimeZone(java.util.TimeZone.getTimeZone("UTC"));}}.format(new java.util.Date());}
    static void sync(Context c,boolean background)throws Exception{
        synchronized(SyncVault.LOCK){
            if(background&&foreground)return;
            String raw=SyncVault.read(c,"session");if(raw==null)return;
            JSONObject auth=new JSONObject(raw);String uid=auth.getJSONObject("user").getString("id"),key="data-"+uid;
            String cached=SyncVault.read(c,key);if(cached==null)return;JSONObject state=new JSONObject(cached);
            if(!uid.equals(state.optString("uid")))throw new IOException("الحساب تغير");
            JSONArray pending=state.optJSONArray("pending");JSONObject restore=state.optJSONObject("restorePlan");
            if((pending==null||pending.length()==0)&&restore==null)return;
            ConnectivityManager cm=(ConnectivityManager)c.getSystemService(Context.CONNECTIVITY_SERVICE);
            NetworkCapabilities caps=cm==null?null:cm.getNetworkCapabilities(cm.getActiveNetwork());
            if(caps==null||!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))throw new IOException("بانتظار الاتصال بالإنترنت");
            Client client=new Client(c,auth);
            try{
                client.refresh();
                if(restore!=null){
                    if(!restore.has("op_id")){restore.put("op_id",UUID.randomUUID().toString());save(c,key,state);}
                    JSONObject result=client.mutate("restore",new JSONObject().put("op_id",restore.getString("op_id")).put("data",restore));
                    state.put("settings",result).put("plan",result.getJSONObject("finance_plan")).put("restorePlan",JSONObject.NULL);save(c,key,state);
                }
                while(pending!=null&&pending.length()>0){
                    if(background&&foreground)break;
                    JSONObject item=pending.getJSONObject(0),data=item.getJSONObject("data");String kind=item.getString("kind");
                    if(!uid.equals(data.optString("user_id")))throw new IOException("الحساب تغير");
                    client.refresh();
                    if("transaction".equals(kind)||"transfer".equals(kind)){
                        JSONObject row=client.insert(kind,data);String field="transfer".equals(kind)?"transfers":"rows";state.put(field,replace(state.optJSONArray(field),row.getString("id"),row));
                    }else{
                        JSONObject result=client.mutate(kind,item);
                        if("profile".equals(kind))state.put("settings",result).put("plan",result.getJSONObject("finance_plan"));
                        else if("edit".equals(kind))state.put("rows",replace(state.optJSONArray("rows"),result.getString("id"),result));
                        else if("delete".equals(kind)||"trash_transaction".equals(kind)){
                            JSONObject deleted=result.optJSONObject("trash");
                            if(data.optBoolean("require_trash")&&deleted==null)throw new IOException("لم يؤكد الخادم حفظ نسخة المحذوفات");
                            state.put("rows",replace(state.optJSONArray("rows"),data.getString("id"),null));
                            state.put("trash",replaceTrash(state.optJSONArray("trash"),data.getString("id"),deleted));
                        }else if("restore_transaction".equals(kind)){
                            state.put("rows",replace(state.optJSONArray("rows"),data.getString("id"),result));
                            state.put("trash",replaceTrash(state.optJSONArray("trash"),data.getString("id"),null));
                        }
                        else throw new IOException("نوع عملية غير معروف");
                    }
                    pending.remove(0);state.put("pending",pending).put("sync_error","");save(c,key,state);
                }
                if(pending==null||pending.length()==0)state.put("last_sync_at",timestamp()).put("sync_error","");save(c,key,state);
            }catch(Exception e){
                state.put("sync_error",e.getMessage()==null?"تعذرت المزامنة":e.getMessage());save(c,key,state);throw e;
            }
        }
    }
}

