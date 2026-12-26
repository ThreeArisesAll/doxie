import os,sys,time,io,logging
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
from roster import HERE,RAW,IDS,refs
from google import genai
from google.genai import types
logging.disable(logging.CRITICAL)
GCP_PROJECT=os.environ.get("GOOGLE_CLOUD_PROJECT") or "kemu-polaris-data-integration"
NB3_MODEL="gemini-nano-banana-3"
master=RAW/'workercat_anime_master.png'
style="""Crisp Japanese hand-inked 2D cel shaded anime chibi game art ONLY, exactly 2.8 heads tall. Clean dark connected outer ink silhouette. No photography, realism, 3D, writing, letters, numbers, symbols, logos, watermarks or scenery. No ground shadow, cast shadow or floor. True 32-bit RGBA transparent background only — absolutely no solid backdrop, no floor shadow, no grid lines, no checkerboard. If alpha unsupported use uniform flat #F5F7FA."""
cat="""S1 biped cat, massive dry lightning struck 360 degree explosive dandelion bedhead nearly burying tiny folded ears, #C7BCB0 tips #87796A base #2A2521 mackerel tabby stripes. Absolute dead-inside exhaustion, flat horizontal heavy eyelids covering two thirds of dull unfocused olive amber #8D835B eyes, deep slate #565A64 eye bags, tiny flat shut mouth. No angry brow, smirk or eye sparkle. Bare striped fur ONLY, zero clothes, only crooked slim matte navy #1E3354 lanyard, tiny silver clip and blank pure white vertical ID card without any marks. One huge dry fluffy striped bottle brush tail. Exactly two furry arms and two legs, four toes per paw."""
def generate(path,prompt,images,ratio='3:2'):
    if path.exists():
        with Image.open(path) as im:
            im.load()
            if max(im.size)>=1800 and abs(im.width/im.height-(1.5 if ratio=='3:2' else 1))<.04 and im.getbbox(): return
        raise ValueError('Inspect cache '+path.name)
    for n in range(9):
        try:
            with genai.Client(vertexai=True,project=GCP_PROJECT,location="global",http_options=types.HttpOptions(timeout=240000,retry_options=types.HttpRetryOptions(attempts=1))) as client:
                parts=[types.Part.from_bytes(data=p.read_bytes(),mime_type='image/jpeg' if p.suffix=='.jpg' else 'image/png') for p in images]
                cfg=types.GenerateContentConfig(response_modalities=['IMAGE'],image_config=types.ImageConfig(aspect_ratio=ratio,image_size='2K',output_mime_type='image/png'))
                with (HERE/'calls.txt').open('a') as f: print(path.name,n+1,file=f)
                r=client.models.generate_content(model=NB3_MODEL,contents=parts+[prompt],config=cfg)
                im=Image.open(io.BytesIO(next(p.inline_data.data for p in r.parts if p.inline_data)))
                im.load()
                print(path.name,im.size,im.mode,im.convert('RGBA').getchannel('A').getextrema(),flush=True)
                tmp=path.with_suffix('.partial')
                im.save(tmp,'PNG')
                tmp.replace(path)
                return
        except Exception as e:
            code=getattr(e,'code',None)
            print(path.name,type(e).__name__,code if isinstance(code,int) else '',flush=True)
            if code not in (429,500,502,503,504) or n==8: raise RuntimeError(path.name) from None
            time.sleep(min(120,18*2**n))
if __name__=='__main__' and sys.argv[1]=='master':
    generate(master,'Redraw the referenced cat in anime form. ONE single centered full body front slight three quarter standing pose slumped shoulders arms limp, paws apart, generous padding. Ignore reference proportions and rendering. '+style+cat,refs(IDS[0]),'1:1')

