package com.masroufi.personal;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
@CapacitorPlugin(name="MasroufiLock")
public class MasroufiLockPlugin extends Plugin {
    @PluginMethod public void configure(PluginCall call){
        getActivity().runOnUiThread(()->{
            if(getActivity() instanceof MainActivity){
                ((MainActivity)getActivity()).configureAppLock();
                call.resolve();
            }else call.reject("تعذر فتح إعدادات القفل");
        });
    }
}
