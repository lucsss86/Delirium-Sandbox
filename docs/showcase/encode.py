#!/usr/bin/env python3
"""Convert real Godot capture frames into small labeled GIFs and MP4s."""
import sys, subprocess, tempfile
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
src=Path(sys.argv[1]); out=Path(sys.argv[2]); out.mkdir(parents=True,exist_ok=True)
scenes={'fred':('PLAYROOM  /  FRED',['fred']), 'ai':('AI HOMERS  /  TEAM FIGHT',['ai']), 'player':('PLAYER  /  SHOT REACTION',['player']), 'animator':('ANIMATOR  /  MUSCULAR KEYS',['animator','animator_play']), 'map':('MAP MAKER  /  GEOMETRY',['map'])}
for key,(title,dirs) in scenes.items():
    frames=[p for d in dirs for p in sorted((src/d).glob('*.png'))]
    if not frames: raise RuntimeError(f'Missing {key} frames')
    font=ImageFont.truetype('DejaVuSans-Bold.ttf',10)
    with tempfile.TemporaryDirectory() as t:
        t=Path(t); images=[]
        for i,p in enumerate(frames):
            im=Image.open(p).convert('RGB'); draw=ImageDraw.Draw(im); w=int(draw.textlength(title,font=font))+20
            draw.rounded_rectangle((7,20,7+w,40),radius=4,fill='#202c42');draw.rectangle((7,23,10,37),fill='#9bb9ff');draw.text((15,24),title,font=font,fill='white')
            im.save(t/f'{i:04d}.png');images.append(im)
        images[0].save(out/f'{key}.gif',save_all=True,append_images=images[1:],duration=67,loop=0,optimize=True)
        subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-framerate','15','-i',str(t/'%04d.png'),'-c:v','libx264','-crf','21','-pix_fmt','yuv420p','-movflags','+faststart',str(out/f'{key}.mp4')],check=True)
        print(key,len(frames),'frames')
