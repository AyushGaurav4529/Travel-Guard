"""Run once after `flutter create`: hardens the generated Android manifest."""
import re
import sys
from pathlib import Path

manifest = Path(__file__).resolve().parents[1] / "android/app/src/main/AndroidManifest.xml"
if not manifest.exists():
    sys.exit("Run `flutter create --platforms=android,ios --org com.yourcompany .` first")
text = manifest.read_text()
# Release builds have no network access unless this is declared.
if "android.permission.INTERNET" not in text:
    text = re.sub(r"(<manifest[^>]*>)",
                  r'\1\n    <uses-permission android:name="android.permission.INTERNET"/>',
                  text, count=1)
# Keep session tokens out of cloud backups.
if "android:allowBackup" not in text:
    text = text.replace("<application", '<application\n        android:allowBackup="false"', 1)
text = re.sub(r'android:label="[^"]*"', 'android:label="TravelGuard AI"', text, count=1)
if "android.permission.INTERNET" not in text or 'allowBackup="false"' not in text:
    sys.exit("Could not patch the manifest")
manifest.write_text(text)
print("Android manifest updated")
