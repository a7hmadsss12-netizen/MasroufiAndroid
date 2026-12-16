package com.masroufi.personal;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.JSObject;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.ActivityCallback;
import androidx.activity.result.ActivityResult;
import android.app.Activity;
import android.content.Intent;
import java.io.OutputStream;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

@CapacitorPlugin(name="MasroufiSecure")
public class SecureStorePlugin extends Plugin {
    private static final java.util.concurrent.ExecutorService SYNC_EXECUTOR=java.util.concurrent.Executors.newSingleThreadExecutor();
    @PluginMethod public void get(PluginCall call){
        synchronized(SyncVault.LOCK){try{
            String value=SyncVault.read(getContext(),call.getString("key"));JSObject out=new JSObject();
            out.put("found",value!=null);if(value!=null)out.put("value",value);call.resolve(out);
        }catch(Exception e){call.reject("تعذر قراءة التخزين المشفر",e);}}
    }
    @PluginMethod public void put(PluginCall call){
        synchronized(SyncVault.LOCK){try{
            String name=call.getString("key"),value=call.getString("value");
            Integer expected=call.getInt("expectedRev");
            if(expected!=null&&name.startsWith("data-")){
                String current=SyncVault.read(getContext(),name);
                int revision=current==null?0:new org.json.JSONObject(current).optInt("_rev",0);
                if(revision!=expected){call.reject("تغيرت البيانات أثناء المزامنة؛ أعد المحاولة","STALE_CACHE");return;}
            }
            SyncVault.write(getContext(),name,value);
            call.resolve();
            if(name.startsWith("data-")){org.json.JSONObject state=new org.json.JSONObject(value);if(state.optJSONArray("pending")!=null&&state.optJSONArray("pending").length()>0||state.optJSONObject("restorePlan")!=null)FinanceSyncWorker.schedule(getContext());}
        }catch(Exception e){call.reject("تعذر حفظ التخزين المشفر",e);}}
    }
    @PluginMethod public void syncNow(PluginCall call){
        SYNC_EXECUTOR.execute(()->{
            try{FinanceSyncWorker.sync(getContext(),false);call.resolve();}
            catch(Exception e){call.reject(e.getMessage()==null?"تعذرت المزامنة":e.getMessage());}
        });
    }
    @PluginMethod public void saveBackup(PluginCall call){
        String name=call.getString("name"),value=call.getString("value");
        if(name==null||!name.matches("Masroufi-backup-[0-9-]+\\.masroufi")||value==null||value.length()>64*1024*1024){call.reject("ملف النسخة غير صالح");return;}
        Intent intent=new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("application/octet-stream");
        intent.putExtra(Intent.EXTRA_TITLE,name);
        startActivityForResult(call,intent,"backupSaved");
    }
    @ActivityCallback private void backupSaved(PluginCall call,ActivityResult result){
        if(call==null)return;
        JSObject out=new JSObject();
        if(result.getResultCode()!=Activity.RESULT_OK||result.getData()==null||result.getData().getData()==null){out.put("cancelled",true);call.resolve(out);return;}
        try(OutputStream stream=getContext().getContentResolver().openOutputStream(result.getData().getData(),"wt")){
            if(stream==null)throw new Exception("no output stream");
            stream.write(call.getString("value").getBytes(StandardCharsets.UTF_8));stream.flush();
        }catch(Exception e){call.reject("تعذر كتابة ملف النسخة",e);return;}
        out.put("cancelled",false);call.resolve(out);
    }
    @PluginMethod public void remove(PluginCall call){
        synchronized(SyncVault.LOCK){try{SyncVault.remove(getContext(),call.getString("key"));call.resolve();}catch(Exception e){call.reject("تعذر حذف التخزين المحلي",e);}}
    }
}
