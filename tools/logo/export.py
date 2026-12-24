import sys, os, json
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mascot as M
app=sys.argv[1]
full=M.compose(scale=0.98).convert('RGB')
fg=M.compose(scale=0.68, transparent=True)
bg=M.background().convert('RGB')
assert full.getextrema() and full.mode=='RGB'
# iOS: overwrite every icon at its own size, opaque
ios=f'{app}/ios/Runner/Assets.xcassets/AppIcon.appiconset'
for n in os.listdir(ios):
    if n.endswith('.png'):
        w,h=Image.open(f'{ios}/{n}').size
        full.resize((w,h),Image.LANCZOS).save(f'{ios}/{n}')
# Android legacy (rounded) + adaptive layers
res=f'{app}/android/app/src/main/res'
for d,legacy,adaptive in [('mdpi',48,108),('hdpi',72,162),('xhdpi',96,216),('xxhdpi',144,324),('xxxhdpi',192,432)]:
    im=full.resize((legacy,legacy),Image.LANCZOS).convert('RGBA')
    m=Image.new('L',(legacy*4,legacy*4),0); ImageDraw.Draw(m).rounded_rectangle([0,0,legacy*4,legacy*4],legacy*4*0.22,fill=255)
    im.putalpha(m.resize((legacy,legacy),Image.LANCZOS)); im.save(f'{res}/mipmap-{d}/ic_launcher.png')
    fg.resize((adaptive,adaptive),Image.LANCZOS).save(f'{res}/mipmap-{d}/ic_launcher_foreground.png')
    bg.resize((adaptive,adaptive),Image.LANCZOS).save(f'{res}/mipmap-{d}/ic_launcher_background.png')
os.makedirs(f'{res}/mipmap-anydpi-v26',exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml','w',newline='\n').write('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''')
os.makedirs(f'{app}/assets',exist_ok=True)
M.compose(scale=0.98,transparent=True).resize((512,512),Image.LANCZOS).save(f'{app}/assets/logo.png')
full.resize((1024,1024),Image.LANCZOS).save(f'{app}/../docs/logo.png')
print('exported')
