"""Targeted stride corrections using previously generated NB3 art."""
import sys
from PIL import Image
from roster import RAW,ROOT,HERE
from sheets import grid,style,generate,IDS,locks
from pack_atlas import slice_sheet
def retake(ids):
    assert len(ids)==3
    src=Image.new('RGBA',(1536,1024))
    for col,i in enumerate(ids):
        im=Image.open(ROOT/i/'atlas.png')
        for row,k in enumerate([1,5]):
            x,y=k%4*512,k//4*512
            src.paste(im.crop((x,y,x+512,y+512)),(col*512,row*512))
    key='_'.join(ids)
    guide=HERE/f'guide_{key}.png'
    src.save(guide)
    path=RAW/f'stride_{key}.png'
    generate(path,grid+style+"""Create the NEXT animation frame for every sprite in exactly the same layout. Keep each character's precise face, hair, outfit and proportions. All six MUST CHANGE ARM AND LEG POSITIONS from the given poses. TOP ROW walking toward SCREEN RIGHT, move into passing step: bring the near leg BACK behind the hips, knee bent, heel raised. Far leg plants under body slightly forward. Swing near arm forward across chest and far arm back. Feet close together in passing stride. BOTTOM ROW running AWAY from us straight up screen, directly from behind, showing LEFT shoe sole HIGH on viewer LEFT, right leg stretched straight DOWN on viewer RIGHT. Show backs, absolutely no faces in bottom row. Column identities in order: """+' / '.join(locks[IDS.index(i)] for i in ids),[guide])
    im=Image.open(path)
    im.thumbnail((900,600))
    im.save(HERE/f'proof_{key}.png')
    print([s.size for s in slice_sheet(path)])
if __name__=='__main__':retake(sys.argv[1:])
