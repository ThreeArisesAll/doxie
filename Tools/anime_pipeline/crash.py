"""Isolate the V6 flat-backdrop artwork without suppressing white clothing."""
from roster import refs,IDS
from PIL import Image
import numpy as np
import cv2
def extract(i):
    rgb=np.asarray(Image.open(refs(i)[1]).convert('RGB')).astype(np.float32)
    bg=rgb[0,0]
    dist=np.abs(rgb-bg).max(2)
    fg=dist>35
    fg[1060:]=dist[1060:]>85
    # Fill enclosed whites and keep main ink silhouette.
    contours,_=cv2.findContours(fg.astype('uint8'),cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE)
    mask=np.zeros(fg.shape,np.uint8)
    cv2.drawContours(mask,[max(contours,key=cv2.contourArea)],-1,1,-1)
    edge=cv2.dilate(mask,np.ones((3,3),np.uint8))>0
    inside=cv2.erode(mask,np.ones((3,3),np.uint8))>0
    alpha=np.where(inside,1,np.clip((dist-27)/84,0,1)*edge)
    out=np.dstack((rgb,255*alpha)).astype('uint8')
    out[alpha==0]=0
    im=Image.fromarray(out)
    return im.crop(im.getbbox())
if __name__=='__main__':
    grid=Image.new('RGB',(900,900),'#1C1C1F')
    for j,i in enumerate(IDS[1:]):
        im=extract(i)
        im.thumbnail((292,292))
        grid.paste(im,(j%3*300,j//3*300),im)
    grid.save('crashes.png')


