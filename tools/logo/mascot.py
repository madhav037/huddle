import math, random, sys
from PIL import Image, ImageDraw, ImageFont
F='C:/Windows/Fonts/bahnschrift.ttf'
PAPER=(246,241,231,255); INK=(22,20,18,255); TOM=(232,85,61,255)
YEL=(247,193,57,255); PINK=(255,138,150,255); BLUSH=(255,150,140,170); WHITE=(255,255,255,255)
S=2048  # supersampled canvas, downsampled at the end
OL=34   # outline width

def font(size):
    f=ImageFont.truetype(F,size)
    f.set_variation_by_axes([700,85]); return f

def background(size=S, doodles=True):
    im=Image.new('RGBA',(size,size),TOM)
    if not doodles: return im
    base=im; im=Image.new('RGBA',(size,size),(0,0,0,0)); d=ImageDraw.Draw(im)
    rnd=random.Random(7); c=(255,226,214,80); w=14
    spots=[(260,300),(1780,260),(240,1760),(1800,1800),(1000,170),(170,1030),(1880,1040),(1000,1900),(520,560),(1530,520),(520,1500),(1530,1520)]
    for i,(x,y) in enumerate(spots):
        k=i%4; r=rnd.randint(46,70)
        if k==0:  # sparkle
            d.line([x-r,y,x+r,y],fill=c,width=w); d.line([x,y-r,x,y+r],fill=c,width=w)
        elif k==1:  # squiggle
            pts=[(x-r*1.4+t*r*0.35, y+math.sin(t*1.3)*r*0.35) for t in range(9)]
            d.line(pts,fill=c,width=w,joint='curve')
        elif k==2:  # ring
            d.ellipse([x-r*0.6,y-r*0.6,x+r*0.6,y+r*0.6],outline=c,width=w)
        else:  # tiny star
            pts=[]
            for j in range(10):
                rr=r*(0.9 if j%2==0 else 0.4); a=-math.pi/2+j*math.pi/5
                pts.append((x+rr*math.cos(a),y+rr*math.sin(a)))
            d.polygon(pts,outline=c,width=w)
    base.alpha_composite(im); return base

def mascot():
    L=Image.new('RGBA',(S,S),(0,0,0,0)); d=ImageDraw.Draw(L)
    x0,y0,x1,y1=560,620,1488,1500; R=110
    # pencil behind the right side (drawn first so body overlaps)
    P=Image.new('RGBA',(S,S),(0,0,0,0)); pd=ImageDraw.Draw(P)
    px0,px1,py0,py1=980,1560,430,560
    pd.rectangle([px0,py0,px1,py1],fill=YEL,outline=INK,width=OL)
    pd.line([px0,(py0+py1)/2,px1,(py0+py1)/2],fill=(220,160,30,255),width=10)
    pd.rounded_rectangle([px1-20,py0,px1+150,py1],40,fill=PINK,outline=INK,width=OL)
    pd.rectangle([px1-40,py0,px1+20,py1],fill=(190,190,200,255),outline=INK,width=OL)
    pd.polygon([(px0,py0),(px0-200,(py0+py1)/2),(px0,py1)],fill=(240,214,170,255),outline=INK)
    pd.line([(px0,py0),(px0-200,(py0+py1)/2),(px0,py1)],fill=INK,width=OL,joint='curve')
    pd.polygon([(px0-130,(py0+py1)/2-24),(px0-200,(py0+py1)/2),(px0-130,(py0+py1)/2+24)],fill=INK)
    P=P.rotate(-38,center=(1290,495),resample=Image.BICUBIC,translate=(60,170))
    L.alpha_composite(P)
    # sticker shadow + body
    d.rounded_rectangle([x0+40,y0+48,x1+40,y1+48],R,fill=INK)
    d.rounded_rectangle([x0,y0,x1,y1],R,fill=PAPER,outline=INK,width=OL)
    # header band
    hb=y0+250
    d.rounded_rectangle([x0,y0,x1,hb],R,fill=INK)
    d.rectangle([x0,hb-R,x1,hb],fill=INK)
    f=font(200); t='ETP'; b=d.textbbox((0,0),t,font=f)
    d.text(((x0+x1)/2-(b[0]+b[2])/2, (y0+hb)/2-(b[1]+b[3])/2+10),t,font=f,fill=PAPER)
    # binder rings
    for cx in (x0+230,x1-230):
        d.rounded_rectangle([cx-40,y0-110,cx+40,y0+90],40,fill=TOM,outline=INK,width=OL)
    # eyes: left open looking up-right (daydreaming), right winking
    ey=hb+200
    lx=x0+290; r=105
    d.ellipse([lx-r,ey-r,lx+r,ey+r],fill=WHITE,outline=INK,width=OL)
    d.ellipse([lx+5,ey-75,lx+85,ey+5],fill=INK)
    d.ellipse([lx+30,ey-62,lx+55,ey-37],fill=WHITE)
    rx=x1-290
    d.arc([rx-95,ey-60,rx+95,ey+90],200,340,fill=INK,width=OL+6)
    # blush
    d.ellipse([x0+120,ey+120,x0+260,ey+200],fill=BLUSH)
    d.ellipse([x1-260,ey+120,x1-120,ey+200],fill=BLUSH)
    # grin with tongue
    mx=(x0+x1)/2; my=ey+150
    M=Image.new('RGBA',(S,S),(0,0,0,0)); md=ImageDraw.Draw(M)
    md.chord([mx-190,my-150,mx+190,my+230],0,180,fill=INK)
    md.ellipse([mx-30,my+70,mx+170,my+300],fill=PINK,outline=INK,width=OL)
    md.line([mx+70,my+120,mx+70,my+220],fill=(220,90,110,255),width=14)
    mask=Image.new('L',(S,S),0); ImageDraw.Draw(mask).chord([mx-190,my-150,mx+190,my+230],0,180,fill=255)
    mask2=Image.new('L',(S,S),0); ImageDraw.Draw(mask2).rectangle([0,0,S,my+340],fill=255)
    L.alpha_composite(M)
    d.chord([mx-190,my-150,mx+190,my+230],0,180,outline=INK,width=OL)
    d.line([mx-190,my+40,mx+190,my+40],fill=INK,width=OL)
    return L

def compose(scale=1.0, rot=-8, doodles=True, transparent=False):
    m=mascot().rotate(rot,center=(S/2,S/2+40),resample=Image.BICUBIC)
    bx=m.getbbox(); c=Image.new('RGBA',(S,S),(0,0,0,0))
    c.alpha_composite(m.crop(bx),((S-(bx[2]-bx[0]))//2,(S-(bx[3]-bx[1]))//2)); m=c
    if scale!=1.0:
        m2=Image.new('RGBA',(S,S),(0,0,0,0)); sz=int(S*scale)
        m2.alpha_composite(m.resize((sz,sz),Image.LANCZOS),((S-sz)//2,(S-sz)//2)); m=m2
    base=Image.new('RGBA',(S,S),(0,0,0,0)) if transparent else background(doodles=doodles)
    base.alpha_composite(m); return base

if __name__=='__main__':
    full=compose(scale=0.98)
    fg=compose(scale=0.68, transparent=True)
    full.resize((1024,1024),Image.LANCZOS).save('icon_full.png')
    fg.resize((1024,1024),Image.LANCZOS).save('icon_fg.png')
    # preview: full as squircle + adaptive (bg + fg) in a circle mask + small size
    prev=Image.new('RGBA',(1660,560),(210,210,210,255))
    sq=full.resize((512,512),Image.LANCZOS); m=Image.new('L',(512,512),0); ImageDraw.Draw(m).rounded_rectangle([0,0,512,512],115,fill=255)
    prev.paste(sq,(20,24),m)
    ad=background(); ad.alpha_composite(fg); ad=ad.resize((512,512),Image.LANCZOS)
    m=Image.new('L',(512,512),0); ImageDraw.Draw(m).ellipse([0,0,512,512],fill=255)
    prev.paste(ad,(560,24),m)
    prev.paste(sq.resize((96,96),Image.LANCZOS),(1120,24),m.resize((96,96)).point(lambda v:0) or None) if False else None
    sm=full.resize((144,144),Image.LANCZOS); mm=Image.new('L',(144,144),0); ImageDraw.Draw(mm).rounded_rectangle([0,0,144,144],32,fill=255)
    prev.paste(sm,(1120,24),mm)
    sm=full.resize((72,72),Image.LANCZOS); mm=Image.new('L',(72,72),0); ImageDraw.Draw(mm).rounded_rectangle([0,0,72,72],16,fill=255)
    prev.paste(sm,(1290,24),mm)
    prev.save('preview.png')
