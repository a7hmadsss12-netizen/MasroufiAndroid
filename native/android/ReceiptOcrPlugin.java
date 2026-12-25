package com.masroufi.personal;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.Base64;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.googlecode.tesseract.android.TessBaseAPI;
import java.io.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

@CapacitorPlugin(name="MasroufiReceiptOCR")
public class ReceiptOcrPlugin extends Plugin {
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private File prepareData() throws IOException {
        File root=new File(getContext().getFilesDir(),"receipt-ocr-4.1.0");
        File dir=new File(root,"tessdata");
        if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("OCR data");
        for(String lang:new String[]{"ara","eng"}){
            String name=lang+".traineddata";
            File dest=new File(dir,name);
            if(dest.isFile()&&dest.length()>100000)continue;
            File temp=new File(dir,name+".tmp");
            try(InputStream in=getContext().getAssets().open("ocr/tessdata/"+name);
                OutputStream out=new FileOutputStream(temp)){
                byte[] buffer=new byte[16384];int n;
                while((n=in.read(buffer))!=-1)out.write(buffer,0,n);
            }
            if(temp.length()<100000||!temp.renameTo(dest))throw new IOException("OCR data");
        }
        return root;
    }
    @PluginMethod public void scan(PluginCall call){
        String image=call.getString("image","");
        if(!image.startsWith("data:image/jpeg;base64,")||image.length()>3000000){
            call.reject("صورة غير صالحة للقراءة");return;
        }
        worker.execute(()->{
            Bitmap bitmap=null;TessBaseAPI tess=null;
            try{
                byte[] raw=Base64.decode(image.substring("data:image/jpeg;base64,".length()),Base64.DEFAULT);
                BitmapFactory.Options options=new BitmapFactory.Options();options.inJustDecodeBounds=true;
                BitmapFactory.decodeByteArray(raw,0,raw.length,options);
                if(options.outWidth<1||options.outHeight<1||(long)options.outWidth*options.outHeight>16000000L)throw new IOException("image size");
                options.inJustDecodeBounds=false;options.inSampleSize=1;
                while(Math.max(options.outWidth,options.outHeight)/options.inSampleSize>2400)options.inSampleSize*=2;
                options.inPreferredConfig=Bitmap.Config.ARGB_8888;
                bitmap=BitmapFactory.decodeByteArray(raw,0,raw.length,options);
                if(bitmap==null)throw new IOException("image decode");
                tess=new TessBaseAPI();
                if(!tess.init(prepareData().getAbsolutePath(),"ara+eng",TessBaseAPI.OEM_LSTM_ONLY))throw new IOException("OCR init");
                tess.setImage(bitmap);
                String value=tess.getUTF8Text();
                JSObject result=new JSObject();result.put("text",value==null?"":value.substring(0,Math.min(value.length(),30000)));call.resolve(result);
            }catch(Exception|LinkageError e){call.reject("تعذرت قراءة الفاتورة. يمكنك إدخال التفاصيل يدوياً.");}
            finally{if(tess!=null)tess.recycle();if(bitmap!=null)bitmap.recycle();}
        });
    }
}
