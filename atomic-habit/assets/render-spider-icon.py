from PIL import Image, ImageDraw
import math
from pathlib import Path
N=1024; K=N/512
def scale(p): return tuple(round(v*K) for v in p)
def bez(p0,p1,p2,p3,n=48):
 return [tuple((1-t)**3*a+3*(1-t)**2*t*b+3*(1-t)*t*t*c+t**3*d for a,b,c,d in zip(p0,p1,p2,p3)) for t in [i/n for i in range(n+1)]]
def polyline(draw,points,fill,width=2): draw.line([scale(p) for p in points],fill=fill,width=round(width*K),joint="curve")
def curve(segments): return [p for seg in segments for p in bez(*seg)]
im=Image.new('RGB',(N,N)); px=im.load()
for y in range(N):
 for x in range(N):
  t=min(1,(x+y)/(N*1.55)); px[x,y]=tuple(round(a+(b-a)*t) for a,b in zip((23,45,87),(3,8,18)))
d=ImageDraw.Draw(im); d.ellipse(scale((40,40,472,472)),outline='#36557d',width=4); d.ellipse(scale((62,62,450,450)),outline='#8e2945',width=3)
mask_points=curve([((256,85),(161,85),(104,147),(104,238)),((104,238),(104,337),(169,397),(256,436)),((256,436),(343,397),(408,337),(408,238)),((408,238),(408,147),(351,85),(256,85))])
mask=Image.new('L',(N,N));ImageDraw.Draw(mask).polygon([scale(p) for p in mask_points],fill=255)
red=Image.new('RGB',(N,N)); r=red.load()
for y in range(N):
 t=y/N; a=(255,76,99);b=(125,9,43)
 for x in range(N): r[x,y]=tuple(round(v+(w-v)*t) for v,w in zip(a,b))
web=ImageDraw.Draw(red)
for p in [(256,75),(115,109),(397,109),(76,245),(436,245),(145,400),(367,400),(256,440)]:polyline(web,[(256,265),p],'#2e1021',5)
for yy,w in [(185,170),(245,180),(312,161),(369,115)]:
 points=[(256-w,yy),(256-w*.55,yy-17),(256,yy+12),(256+w*.55,yy-17),(256+w,yy)]
 polyline(web,points,'#341021',5)
im.paste(red,(0,0),mask);d=ImageDraw.Draw(im);polyline(d,mask_points,'#ff7185',3)
left=curve([((132,190),(161,173),(196,195),(236,245)),((236,245),(210,282),(164,291),(145,255)),((145,255),(132,231),(128,214),(132,190))])
inside=curve([((139,198),(163,189),(189,208),(222,246)),((222,246),(205,267),(174,273),(159,247)),((159,247),(148,229),(142,212),(139,198))])
for pts,col in [(left,'#080e1c'),(inside,'#f6fbff')]:
 d.polygon([scale(p) for p in pts],fill=col);d.polygon([scale((512-x,y)) for x,y in pts],fill=col)
out=Path(__file__).resolve().parent
for size in [192,512]:im.resize((size,size),Image.Resampling.LANCZOS).save(out/f'spider-{size}.png',optimize=True)
android=out.parent.parent/'native-build/android/res'
for folder,size in [('mipmap-mdpi',48),('mipmap-hdpi',72),('mipmap-xhdpi',96),('mipmap-xxhdpi',144),('mipmap-xxxhdpi',192)]:im.resize((size,size),Image.Resampling.LANCZOS).save(android/folder/'ic_launcher.png',optimize=True)
im.resize((256,256),Image.Resampling.LANCZOS).save(out/'spider.ico',format='ICO',sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])
