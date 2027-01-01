"""Generate native runner boilerplate from the installed pinned Flutter SDK.
No app source is overwritten, and the preview has a distinct application ID."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
missing = [platform for platform in ('android', 'windows') if not (root/platform).exists()]
if not missing:
    print('Native runners already exist.')
    raise SystemExit(0)
with tempfile.TemporaryDirectory() as temp:
    dest = Path(temp)/'atomic_habit'
    flutter = shutil.which('flutter') or shutil.which('flutter.bat')
    if not flutter:
        raise SystemExit('Flutter must be installed and available in PATH.')
    subprocess.run([flutter, 'create', '--no-pub', '--platforms='+','.join(missing),
                    '--org', 'com.atomichabit.preview', '--project-name', 'atomic_habit', str(dest)],
                   check=True, shell=flutter.lower().endswith('.bat'))
    for platform in missing:
        shutil.copytree(dest/platform, root/platform)
if 'android' in missing:
    manifest = root/'android/app/src/main/AndroidManifest.xml'
    source = manifest.read_text()
    source = source.replace('<application', '<uses-permission android:name="android.permission.INTERNET" />\n    <application', 1)
    source = source.replace('android:label="atomic_habit"', 'android:label="Spidey Tracker Preview"')
    manifest.write_text(source)
    # Use the existing logo, not Flutter's default marker.
    from shutil import copyfile
    for icon in (root/'android/app/src/main/res').glob('mipmap-*/ic_launcher.png'):
        copyfile(root/'assets/logo.png', icon)
if 'windows' in missing:
    icon = root.parent/'atomic-habit/assets/spider.ico'
    target = root/'windows/runner/resources/app_icon.ico'
    if icon.exists():
        shutil.copyfile(icon,target)
print('Generated separate preview native runners. Inspect and commit them before production release.')
