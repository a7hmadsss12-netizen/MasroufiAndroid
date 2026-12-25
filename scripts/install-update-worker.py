from pathlib import Path
import shutil
import xml.etree.ElementTree as ET
app=Path("android/app")
pkg=app/"src/main/java/com/masroufi/personal"
pkg.mkdir(parents=True,exist_ok=True)
for src in Path("native/android").glob("*.java"):
    shutil.copy2(src,pkg/src.name)
manifest=app/"src/main/AndroidManifest.xml"
ns="http://schemas.android.com/apk/res/android"
ET.register_namespace("android",ns)
root=ET.parse(manifest)
if not any(e.get("{"+ns+"}name")=="android.permission.POST_NOTIFICATIONS" for e in root.getroot().findall("uses-permission")):
    ET.SubElement(root.getroot(),"uses-permission",{"{"+ns+"}name":"android.permission.POST_NOTIFICATIONS"})
for permission in ("android.permission.USE_BIOMETRIC", "android.permission.USE_FINGERPRINT"):
    if not any(e.get("{"+ns+"}name")==permission for e in root.getroot().findall("uses-permission")):
        ET.SubElement(root.getroot(),"uses-permission",{"{"+ns+"}name":permission})
application=root.getroot().find("application")
application.set("{"+ns+"}allowBackup","false")
root.write(manifest,encoding="utf-8",xml_declaration=True)
gradle=app/"build.gradle"
s=gradle.read_text()
assert "dependencies {" in s
gradle.write_text(s.replace("dependencies {","dependencies {\n    implementation 'androidx.work:work-runtime:2.10.1'\n    implementation 'androidx.biometric:biometric:1.1.0'\n    implementation 'cz.adaptech.tesseract4android:tesseract4android:4.9.0'\n",1))


root_gradle=Path("android/build.gradle")
with root_gradle.open("a") as out:
    out.write("\nallprojects { repositories { maven { url 'https://jitpack.io'; content { includeGroup 'cz.adaptech.tesseract4android' } } } }\n")
