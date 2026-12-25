import glob,sys
from PIL import Image
fs=sorted(glob.glob('out/%s*.png'%(sys.argv[6] if len(sys.argv)>6 else '0'))); h=int(sys.argv[2]); cols=int(sys.argv[3]); gap=int(sys.argv[4]) if len(sys.argv)>4 else 16
bg=sys.argv[5] if len(sys.argv)>5 else '#ffffff'
ims=[Image.open(f).convert('RGB') for f in fs]; ims=[i.resize((i.width*h//i.height,h),Image.LANCZOS) for i in ims]
w=ims[0].width; rows=-(-len(ims)//cols)
o=Image.new('RGB',(cols*(w+gap)+gap,rows*(h+gap)+gap),bg)
for k,i in enumerate(ims): o.paste(i,(gap+(k%cols)*(w+gap),gap+(k//cols)*(h+gap)))
o.save(sys.argv[1])
