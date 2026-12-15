package com.masroufi.personal;
import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import androidx.annotation.NonNull;
import androidx.work.Worker;
import androidx.work.WorkerParameters;
import org.json.JSONArray;
import org.json.JSONObject;
import java.net.URL;
import java.net.HttpURLConnection;
import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;

public class UpdateWorker extends Worker {
    private static final String CHANNEL="approved_updates";
    private static final String REPO="a7hmadsss12-netizen/MasroufiAndroid";
    public UpdateWorker(@NonNull Context c,@NonNull WorkerParameters p){super(c,p);}
    public static void createChannel(Context c){
        if(Build.VERSION.SDK_INT>=26){
            NotificationChannel channel=new NotificationChannel(CHANNEL,"تحديثات مصروفي",NotificationManager.IMPORTANCE_DEFAULT);
            channel.setDescription("تنبيه عند نشر إصدار معتمد جديد");
            c.getSystemService(NotificationManager.class).createNotificationChannel(channel);
        }
    }
    static int compare(String a,String b){
        if(a==null||b==null||!a.matches("\\d+\\.\\d+\\.\\d+")||!b.matches("\\d+\\.\\d+\\.\\d+"))return 0;
        String[] x=a.split("\\."),y=b.split("\\.");
        for(int i=0;i<3;i++){int c=Long.compare(Long.parseLong(x[i]),Long.parseLong(y[i]));if(c!=0)return c;}return 0;
    }
    @NonNull @Override public Result doWork(){
        Context c=getApplicationContext();
        NotificationManager nm=c.getSystemService(NotificationManager.class);
        createChannel(c);
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return Result.success();
        if(!nm.areNotificationsEnabled())return Result.success();
        if(Build.VERSION.SDK_INT>=26&&nm.getNotificationChannel(CHANNEL).getImportance()==NotificationManager.IMPORTANCE_NONE)return Result.success();
        SharedPreferences prefs=c.getSharedPreferences("masroufi_release_notifications",Context.MODE_PRIVATE);
        HttpURLConnection conn=null;
        try{
            String installed=c.getPackageManager().getPackageInfo(c.getPackageName(),0).versionName;
            if(compare(prefs.getString("notified","0.0.0"),installed)<=0)nm.cancel(3101);
            conn=(HttpURLConnection)new URL("https://api.github.com/repos/"+REPO+"/releases/latest").openConnection();
            conn.setConnectTimeout(10000);conn.setReadTimeout(10000);conn.setRequestProperty("Accept","application/vnd.github+json");
            conn.setRequestProperty("User-Agent","Masroufi-Android-Updater");conn.setUseCaches(false);
            int code=conn.getResponseCode();if(code==404)return Result.success();if(code!=200)return Result.retry();
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            try(InputStream in=conn.getInputStream()){byte[] buf=new byte[4096];int n;while((n=in.read(buf))!=-1){out.write(buf,0,n);if(out.size()>1048576)return Result.failure();}}
            JSONObject release=new JSONObject(out.toString(StandardCharsets.UTF_8.name()));
            String tag=release.optString("tag_name");
            if(!tag.matches("v\\d+\\.\\d+\\.\\d+")||release.optBoolean("draft")||release.optBoolean("prerelease"))return Result.success();
            String version=tag.substring(1);
            if(compare(version,installed)<=0||compare(version,prefs.getString("notified","0.0.0"))<=0)return Result.success();
            String expected="https://github.com/"+REPO+"/releases/download/"+tag+"/Masroufi.apk";
            JSONArray assets=release.optJSONArray("assets");boolean valid=false;
            if(assets!=null)for(int i=0;i<assets.length();i++){JSONObject a=assets.optJSONObject(i);if(a!=null&&"Masroufi.apk".equals(a.optString("name"))&&"uploaded".equals(a.optString("state"))&&expected.equals(a.optString("browser_download_url"))&&a.optLong("size")>0){valid=true;break;}}
            if(!valid)return Result.success();
            synchronized(UpdateWorker.class){
                if(compare(version,prefs.getString("notified","0.0.0"))<=0)return Result.success();
                Intent intent=new Intent(c,MainActivity.class).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
                PendingIntent pi=PendingIntent.getActivity(c,3101,intent,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
                Notification.Builder nb=Build.VERSION.SDK_INT>=26?new Notification.Builder(c,CHANNEL):new Notification.Builder(c);
                nb.setSmallIcon(android.R.drawable.stat_sys_download_done).setContentTitle("تحديث جديد لمصروفي")
                  .setContentText("الإصدار المعتمد V"+version+" متوفر الآن. افتح التطبيق للتحميل.")
                  .setContentIntent(pi).setAutoCancel(true);
                if(Build.VERSION.SDK_INT<26)nb.setDefaults(Notification.DEFAULT_ALL);
                nm.notify(3101,nb.build());prefs.edit().putString("notified",version).apply();
            }
            return Result.success();
        }catch(Exception e){return Result.retry();}finally{if(conn!=null)conn.disconnect();}
    }
}
