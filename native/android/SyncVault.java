package com.masroufi.personal;
import android.content.Context;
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

final class SyncVault {
    static final Object LOCK=new Object();
    private static final String ALIAS="masroufi.cache.aes.v1";
    private static SecretKey key() throws Exception{
        KeyStore ks=KeyStore.getInstance("AndroidKeyStore");ks.load(null);
        if(ks.containsAlias(ALIAS))return (SecretKey)ks.getKey(ALIAS,null);
        KeyGenerator g=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).setRandomizedEncryptionRequired(true).build());return g.generateKey();
    }
    private static AtomicFile file(Context c,String name)throws Exception{
        if(name==null||!name.matches("session|data-[a-zA-Z0-9_-]{1,80}"))throw new Exception("invalid storage key");
        return new AtomicFile(new File(c.getNoBackupFilesDir(),"masroufi-"+name+".enc"));
    }
    static String read(Context c,String name)throws Exception{
        AtomicFile f=file(c,name);if(!f.getBaseFile().exists()&&!new File(f.getBaseFile().getPath()+".bak").exists())return null;
        byte[] data=f.readFully();if(data.length<29||data[0]!=1)throw new Exception("invalid cache");
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Arrays.copyOfRange(data,1,13)));cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
        byte[] plain=cipher.doFinal(data,13,data.length-13);try{return new String(plain,StandardCharsets.UTF_8);}finally{Arrays.fill(plain,(byte)0);}
    }
    static void write(Context c,String name,String value)throws Exception{
        if(value==null)throw new Exception("missing value");AtomicFile f=file(c,name);FileOutputStream stream=null;
        byte[] plain=value.getBytes(StandardCharsets.UTF_8);Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.ENCRYPT_MODE,key());cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));byte[] encrypted;try{encrypted=cipher.doFinal(plain);}finally{Arrays.fill(plain,(byte)0);}
        byte[] iv=cipher.getIV();if(iv.length!=12)throw new Exception("invalid IV");
        try{stream=f.startWrite();stream.write(1);stream.write(iv);stream.write(encrypted);f.finishWrite(stream);}catch(Exception e){if(stream!=null)f.failWrite(stream);throw e;}
    }
    static void remove(Context c,String name)throws Exception{file(c,name).delete();}
}
