"""Invented lines only, with a returning character, separate clips and emotion changes."""
import sys,json,base64,subprocess,pathlib
root=pathlib.Path.cwd()
worker=subprocess.Popen([sys.executable,'-I','-B',sys.argv[1],str(pathlib.Path(sys.executable).parents[2])],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
lines=[
 (1,"neutral","I thought I saw the light."),
 (0,"neutral","She paused to catch her breath."),
 (1,"curious","Did you see it too?"),
 (2,"neutral","That was a long time ago."),
 (1,"neutral","You never told me the rest."),
 (1,"soft","Someone's at the door."),
 (1,"urgent","Get away from the window!"),
 (0,"neutral","The railway ran north for thirty miles before turning east toward the sea."),
 (1,"neutral","I thought I saw the light.")]
for i,(role,tone,text) in enumerate(lines):
    req=dict(role=role,tone=tone,text=text,tailMS=180)
    worker.stdin.write(json.dumps(req).encode()+b'\n');worker.stdin.flush()
    clip=json.loads(worker.stdout.readline())
    wav=base64.b64decode(clip['wav'])
    print(i,clip['voice'],round(len(wav)/48000,2),flush=True)
    (root/'build'/f'{sys.argv[2]}{i}.wav').write_bytes(wav)
    if i==0:first=wav
assert first==wav
worker.stdin.close()
assert worker.wait()==0
