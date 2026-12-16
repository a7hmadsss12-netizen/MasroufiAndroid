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
    private static final String ALIAS="masroufi.cache.aes.v1";
    private static final Object LOCK=new Object();
    private SecretKey key() throws Exception{
        KeyStore ks=KeyStore.getInstance("AndroidKeyStore");ks.load(null);
        if(ks.containsAlias(ALIAS))return (SecretKey)ks.getKey(ALIAS,null);
        KeyGenerator g=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).setRandomizedEncryptionRequired(true).build());
        return g.generateKey();
    }
    private AtomicFile file(String name) throws Exception{
        if(name==null||!name.matches("session|data-[a-zA-Z0-9_-]{1,80}"))throw new Exception("invalid storage key");
        return new AtomicFile(new File(getContext().getNoBackupFilesDir(),"masroufi-"+name+".enc"));
    }
    @PluginMethod public void get(PluginCall call){
        synchronized(LOCK){try{
            String name=call.getString("key");AtomicFile f=file(name);JSObject out=new JSObject();
            if(!f.getBaseFile().exists()&&!new File(f.getBaseFile().getPath()+".bak").exists()){out.put("found",false);call.resolve(out);return;}
            byte[] data=f.readFully();if(data.length<29||data[0]!=1)throw new Exception("invalid cache");
            Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Arrays.copyOfRange(data,1,13)));
            c.updateAAD(name.getBytes(StandardCharsets.UTF_8));
            byte[] plain=c.doFinal(data,13,data.length-13);
            out.put("found",true);out.put("value",new String(plain,StandardCharsets.UTF_8));Arrays.fill(plain,(byte)0);call.resolve(out);
        }catch(Exception e){call.reject("تعذر قراءة التخزين المشفر",e);}}
    }
    @PluginMethod public void put(PluginCall call){
        synchronized(LOCK){AtomicFile f=null;FileOutputStream stream=null;try{
            String name=call.getString("key"),value=call.getString("value");f=file(name);
            if(value==null)throw new Exception("missing value");
            byte[] plain=value.getBytes(StandardCharsets.UTF_8);
            Cipher c=Cipher.getInstance("AES/GCM/NoPadding");c.init(Cipher.ENCRYPT_MODE,key());
            c.updateAAD(name.getBytes(StandardCharsets.UTF_8));byte[] encrypted=c.doFinal(plain);Arrays.fill(plain,(byte)0);
            byte[] iv=c.getIV();if(iv.length!=12)throw new Exception("invalid IV");
            stream=f.startWrite();stream.write(1);stream.write(iv);stream.write(encrypted);f.finishWrite(stream);stream=null;call.resolve();
        }catch(Exception e){if(f!=null&&stream!=null)f.failWrite(stream);call.reject("تعذر حفظ التخزين المشفر",e);}}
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
        synchronized(LOCK){try{file(call.getString("key")).delete();call.resolve();}catch(Exception e){call.reject("تعذر حذف التخزين المحلي",e);}}
    }
}
