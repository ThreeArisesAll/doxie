from roster import HERE,ROOT,IDS,RAW
from pack_atlas import pack
from PIL import Image
import sys
for i in sys.argv[1:] or IDS:
    if not (RAW/f'{i}_B.png').exists() or not (RAW/f'{i}_A.png').exists():continue
    try:
        pack(i)
        im=Image.open(ROOT/i/'atlas.png')
        im.thumbnail((720,540))
        bg=Image.new('RGB',im.size,'#363638')
        bg.paste(im,mask=im)
        bg.save(HERE/(i+'.png'))
        print(i,'ok',flush=True)
    except Exception as e:print(i,e,flush=True)
