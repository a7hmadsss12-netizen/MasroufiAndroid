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
root.write(manifest,encoding="utf-8",xml_declaration=True)
gradle=app/"build.gradle"
s=gradle.read_text()
assert "dependencies {" in s
gradle.write_text(s.replace("dependencies {","dependencies {\n    implementation 'androidx.work:work-runtime:2.10.1'\n",1))
