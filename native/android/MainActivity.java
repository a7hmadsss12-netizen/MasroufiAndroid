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
    @Override public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        UpdateWorker.createChannel(this);
        Constraints network=new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build();
        WorkManager.getInstance(this).enqueueUniquePeriodicWork("masroufi-update-periodic",
            ExistingPeriodicWorkPolicy.KEEP,new PeriodicWorkRequest.Builder(UpdateWorker.class,15,TimeUnit.MINUTES).setConstraints(network).build());
        if(Build.VERSION.SDK_INT>=33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED
            && !getPreferences(MODE_PRIVATE).getBoolean("askedUpdateNotifications",false)){
            getPreferences(MODE_PRIVATE).edit().putBoolean("askedUpdateNotifications",true).apply();
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},NOTIFY_PERMISSION);
        }
    }
    @Override public void onResume(){super.onResume();checkUpdates();}
    private void checkUpdates(){
        WorkManager.getInstance(this).enqueueUniqueWork("masroufi-update-now",ExistingWorkPolicy.KEEP,
          new OneTimeWorkRequest.Builder(UpdateWorker.class).setConstraints(new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build());
    }
    @Override public void onRequestPermissionsResult(int requestCode,String[] permissions,int[] results){
        super.onRequestPermissionsResult(requestCode,permissions,results);
        if(requestCode==NOTIFY_PERMISSION)checkUpdates();
    }
}
