package com.masroufi.personal;
import android.Manifest;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import com.getcapacitor.BridgeActivity;
import androidx.work.*;
import java.util.concurrent.TimeUnit;

public class MainActivity extends BridgeActivity {
    private static final int NOTIFY_PERMISSION=410;
    private AppLock lock;
    @Override public void onCreate(Bundle savedInstanceState) {
        FinanceSyncWorker.foreground=true;
        registerPlugin(MasroufiLockPlugin.class);
        registerPlugin(SecureStorePlugin.class);
        registerPlugin(ReceiptOcrPlugin.class);
        super.onCreate(savedInstanceState);
        lock=new AppLock(this,getBridge().getWebView());
        lock.prepare();
        UpdateWorker.createChannel(this);
        FinanceSyncWorker.periodic(this);
        Constraints network=new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build();
        WorkManager.getInstance(this).enqueueUniquePeriodicWork("masroufi-update-periodic",
            ExistingPeriodicWorkPolicy.KEEP,new PeriodicWorkRequest.Builder(UpdateWorker.class,15,TimeUnit.MINUTES).setConstraints(network).build());
        if(Build.VERSION.SDK_INT>=33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED
            && !getPreferences(MODE_PRIVATE).getBoolean("askedUpdateNotifications",false)){
            getPreferences(MODE_PRIVATE).edit().putBoolean("askedUpdateNotifications",true).apply();
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},NOTIFY_PERMISSION);
        }
    }
    @Override public void onResume(){FinanceSyncWorker.foreground=true;super.onResume();if(lock!=null)lock.resume();checkUpdates();}
    @Override public void onPause(){if(lock!=null)lock.pause();FinanceSyncWorker.foreground=false;super.onPause();FinanceSyncWorker.schedule(this);}
    @Override public void onStop(){if(lock!=null)lock.stop();super.onStop();}
    @Override public void onDestroy(){if(lock!=null)lock.destroy();super.onDestroy();}
    public void configureAppLock(){if(lock!=null)lock.configure();}
    private void checkUpdates(){
        WorkManager.getInstance(this).enqueueUniqueWork("masroufi-update-now",ExistingWorkPolicy.KEEP,
          new OneTimeWorkRequest.Builder(UpdateWorker.class).setConstraints(new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build());
    }
    @Override public void onRequestPermissionsResult(int requestCode,String[] permissions,int[] results){
        super.onRequestPermissionsResult(requestCode,permissions,results);
        if(requestCode==NOTIFY_PERMISSION)checkUpdates();
    }
}

