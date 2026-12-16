package com.masroufi.personal;
import android.app.Activity;
import androidx.fragment.app.FragmentActivity;
import androidx.biometric.BiometricManager;
import androidx.biometric.BiometricPrompt;
import androidx.core.content.ContextCompat;
import android.app.AlertDialog;
import android.content.Context;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.View;
import android.view.WindowManager;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.util.Base64;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

final class AppLock {
    private static final int ITERATIONS=210000;
    private final Activity activity;
    private final View content;
    private final SharedPreferences prefs;
    private AlertDialog gate,settings;
    private boolean locked=false,biometricRunning=false;
    private BiometricPrompt prompt;
    private boolean bioReady(){return BiometricManager.from(activity).canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)==BiometricManager.BIOMETRIC_SUCCESS;}
    private boolean bioEnabled(){return prefs.getBoolean("biometric",false);}
    private void authenticateBio(Runnable success){
        if(biometricRunning||!bioReady()||!(activity instanceof FragmentActivity))return;
        biometricRunning=true;
        prompt=new BiometricPrompt((FragmentActivity)activity,ContextCompat.getMainExecutor(activity),new BiometricPrompt.AuthenticationCallback(){
            @Override public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result){biometricRunning=false;prompt=null;if(!activity.isFinishing()&&!activity.isDestroyed())success.run();}
            @Override public void onAuthenticationError(int code,CharSequence msg){biometricRunning=false;prompt=null;}
        });
        prompt.authenticate(new BiometricPrompt.PromptInfo.Builder().setTitle("فتح مصروفي بالبصمة").setSubtitle("استخدم القياسات الحيوية المسجلة على هاتفك").setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG).setNegativeButtonText("استخدام الرمز").build());
    }
    private void unlock(AlertDialog d){if(gate!=d||!locked)return;locked=false;gate=null;d.dismiss();content.setVisibility(View.VISIBLE);privacy(false);}
    AppLock(Activity activity,View content){
        this.activity=activity;this.content=content;
        prefs=activity.getSharedPreferences("masroufi_app_lock_v1",Context.MODE_PRIVATE);
    }
    private boolean enabled(){return prefs.contains("verifier");}
    private boolean pin(){return prefs.getBoolean("pin",true);}
    private void privacy(boolean on){
        if(on)activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        else activity.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
    }
    void prepare(){locked=enabled();privacy(locked);if(locked)content.setVisibility(View.INVISIBLE);}
    void resume(){
        if(locked&&enabled())showGate();
        else{content.setVisibility(View.VISIBLE);privacy(false);}
    }
    void pause(){privacy(true);}
    void stop(){
        if(prompt!=null){prompt.cancelAuthentication();prompt=null;biometricRunning=false;}
        if(settings!=null){settings.dismiss();settings=null;}
        if(enabled()){locked=true;privacy(true);content.setVisibility(View.INVISIBLE);}
        if(gate!=null){gate.dismiss();gate=null;}
    }
    void destroy(){if(prompt!=null)prompt.cancelAuthentication();if(gate!=null)gate.dismiss();if(settings!=null)settings.dismiss();}
    private byte[] derive(String value,byte[] salt)throws Exception{
        char[] chars=value.toCharArray();
        PBEKeySpec spec=new PBEKeySpec(chars,salt,ITERATIONS,256);
        try{return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();}
        finally{spec.clearPassword();Arrays.fill(chars,'\0');}
    }
    private String normalize(String value,boolean numeric){
        if(!numeric)return value;
        StringBuilder b=new StringBuilder();
        for(int i=0;i<value.length();i++){int d=Character.digit(value.charAt(i),10);if(d<0)return value;b.append(d);}
        return b.toString();
    }
    private String check(String value){
        long now=System.currentTimeMillis(),until=prefs.getLong("retry_after",0);
        if(until>now)return "حاول بعد "+Math.max(1,(until-now+999)/1000)+" ثانية";
        try{
            if(value.length()>128)return "الرمز غير صحيح";
            byte[] salt=Base64.decode(prefs.getString("salt",""),Base64.NO_WRAP);
            byte[] expected=Base64.decode(prefs.getString("verifier",""),Base64.NO_WRAP);
            byte[] actual=derive(normalize(value,pin()),salt);
            boolean ok=MessageDigest.isEqual(expected,actual);
            Arrays.fill(actual,(byte)0);
            if(ok){prefs.edit().remove("failures").remove("retry_after").apply();return null;}
            int failures=Math.min(100,prefs.getInt("failures",0)+1);
            long delay=failures<5?0:Math.min(300000L,30000L*(1L<<Math.min(4,failures-5)));
            prefs.edit().putInt("failures",failures).putLong("retry_after",now+delay).commit();
            return delay>0?"الرمز غير صحيح. حاول بعد "+delay/1000+" ثانية":"الرمز غير صحيح";
        }catch(Exception e){return "تعذر التحقق من القفل المحلي";}
    }
    private LinearLayout form(){
        LinearLayout box=new LinearLayout(activity);box.setOrientation(LinearLayout.VERTICAL);
        int pad=(int)(24*activity.getResources().getDisplayMetrics().density);
        box.setPadding(pad,pad/2,pad,pad/2);box.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);return box;
    }
    private EditText field(LinearLayout box,boolean numeric,String hint){
        EditText e=new EditText(activity);
        e.setSingleLine(true);e.setHint(hint);
        e.setInputType(numeric?InputType.TYPE_CLASS_NUMBER|InputType.TYPE_NUMBER_VARIATION_PASSWORD:InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);
        e.setTextDirection(View.TEXT_DIRECTION_LTR);
        e.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(128)});
        box.addView(e,new LinearLayout.LayoutParams(-1,-2));return e;
    }
    private void showGate(){
        if(activity.isFinishing()||activity.isDestroyed()||(gate!=null&&gate.isShowing()))return;
        locked=true;privacy(true);content.setVisibility(View.INVISIBLE);
        LinearLayout box=form();
        TextView info=new TextView(activity);info.setText("أدخل "+(pin()?"رمز PIN":"كلمة المرور")+" لفتح مصروفي.");box.addView(info);
        EditText value=field(box,pin(),pin()?"رمز PIN":"كلمة المرور");
        if(bioEnabled()&&bioReady()){android.widget.Button bio=new android.widget.Button(activity);bio.setText("فتح بالبصمة");box.addView(bio);bio.setOnClickListener(v->{if(gate!=null){AlertDialog current=gate;authenticateBio(()->unlock(current));}});}
        AlertDialog d=new AlertDialog.Builder(activity).setTitle("مصروفي · التطبيق مقفل").setView(box)
          .setCancelable(false).setPositiveButton("فتح",null).setNegativeButton("خروج",(a,b)->activity.finish()).create();
        gate=d;d.setCanceledOnTouchOutside(false);d.show();
        if(d.getWindow()!=null){d.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);d.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE);}
        value.requestFocus();
        d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String error=check(value.getText().toString());value.setText("");
            if(error!=null){value.setError(error);return;}
            unlock(d);
        });
    }
    void configure(){
        if(locked||activity.isFinishing()||activity.isDestroyed()||(settings!=null&&settings.isShowing()))return;
        if(enabled())verifyForSettings();else chooseType();
    }
    private void showSettings(AlertDialog d){
        settings=d;d.show();
        if(d.getWindow()!=null)d.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    }
    private void verifyForSettings(){
        LinearLayout box=form();EditText value=field(box,pin(),"الرمز الحالي");
        AlertDialog d=new AlertDialog.Builder(activity).setTitle("تأكيد القفل الحالي").setView(box)
          .setPositiveButton("متابعة",null).setNegativeButton("إلغاء",null).create();
        showSettings(d);
        d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String error=check(value.getText().toString());value.setText("");
            if(error!=null){value.setError(error);return;}d.dismiss();settings=null;chooseAction();
        });
    }
    private void chooseAction(){
        AlertDialog d=new AlertDialog.Builder(activity).setTitle("قفل التطبيق مفعّل")
          .setItems(new String[]{"تغيير الرمز أو كلمة المرور",bioEnabled()?"إيقاف فتح البصمة":"تفعيل فتح البصمة","إلغاء قفل التطبيق"},(a,i)->{
            settings=null;if(i==0)chooseType();else if(i==1){
                if(bioEnabled()){prefs.edit().putBoolean("biometric",false).apply();android.widget.Toast.makeText(activity,"تم إيقاف البصمة",0).show();}
                else if(!bioReady()){android.widget.Toast.makeText(activity,"سجّل بصمة قوية في إعدادات الهاتف أولاً",1).show();}
                else authenticateBio(()->{if(!locked&&enabled()){prefs.edit().putBoolean("biometric",true).commit();android.widget.Toast.makeText(activity,"تم تفعيل البصمة",0).show();}});
            }else{
                AlertDialog confirm=new AlertDialog.Builder(activity).setTitle("إلغاء القفل؟")
                  .setMessage("لن يُطلب الرمز عند فتح التطبيق على هذا الهاتف.")
                  .setNegativeButton("رجوع",null).setPositiveButton("إلغاء القفل",(x,y)->{
                    if(prefs.edit().clear().commit()){locked=false;content.setVisibility(View.VISIBLE);privacy(false);}
                  }).create();showSettings(confirm);
            }
          }).setNegativeButton("إغلاق",null).create();showSettings(d);
    }
    private void chooseType(){
        AlertDialog d=new AlertDialog.Builder(activity).setTitle("اختر نوع قفل التطبيق")
          .setItems(new String[]{"رمز PIN (4–8 أرقام)","كلمة مرور (6 أحرف على الأقل)"},(a,i)->{settings=null;setup(i==0);})
          .setNegativeButton("إلغاء",null).create();showSettings(d);
    }
    private void setup(boolean numeric){
        LinearLayout box=form();
        TextView hint=new TextView(activity);hint.setText("هذا القفل خاص بهذا الهاتف. احفظ الرمز جيداً؛ استعادته غير متاحة من الحساب السحابي.");box.addView(hint);
        EditText first=field(box,numeric,numeric?"الرمز الجديد":"كلمة المرور الجديدة");
        EditText second=field(box,numeric,"تأكيد "+(numeric?"الرمز":"كلمة المرور"));
        AlertDialog d=new AlertDialog.Builder(activity).setTitle("تفعيل قفل مصروفي").setView(box)
          .setNegativeButton("إلغاء",null).setPositiveButton("حفظ",null).create();
        showSettings(d);
        d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String a=normalize(first.getText().toString(),numeric),b=normalize(second.getText().toString(),numeric);
            if(numeric?!a.matches("[0-9]{4,8}"):a.length()<6||a.length()>128||a.trim().isEmpty()){
                first.setError(numeric?"أدخل 4–8 أرقام":"أدخل 6 أحرف على الأقل");return;
            }
            if(!a.equals(b)){second.setError("الرمزان غير متطابقين");return;}
            try{
                byte[] salt=new byte[32];new SecureRandom().nextBytes(salt);byte[] hash=derive(a,salt);
                boolean saved=prefs.edit().putBoolean("pin",numeric).putString("salt",Base64.encodeToString(salt,Base64.NO_WRAP))
                  .putString("verifier",Base64.encodeToString(hash,Base64.NO_WRAP)).putBoolean("biometric",false).remove("failures").remove("retry_after").commit();
                Arrays.fill(hash,(byte)0);if(!saved)throw new Exception("save failed");
                first.setText("");second.setText("");d.dismiss();settings=null;
                android.widget.Toast.makeText(activity,"تم تفعيل قفل التطبيق",android.widget.Toast.LENGTH_SHORT).show();
            }catch(Exception e){first.setError("تعذر حفظ القفل. حاول مرة أخرى.");}
        });
    }
}
