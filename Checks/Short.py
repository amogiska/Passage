import sys,subprocess,json,base64,pathlib
p=subprocess.Popen([sys.executable,'-I','-B',sys.argv[1],str(pathlib.Path(sys.executable).parents[2])],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
for i,t in enumerate(["Yes.","Why?","Oh.","I do.","No,","Wait,","Are you sure?","Until morning.","That's true.","I remember the way home."]):
    req=dict(text=t,tone='curious' if '?' in t else 'neutral',role=1,tailMS=150)
    p.stdin.write(json.dumps(req).encode()+b'\n');p.stdin.flush()
    clip=json.loads(p.stdout.readline())
    wav=base64.b64decode(clip['wav'])
    pathlib.Path('build/'+sys.argv[2]+str(i)+'.wav').write_bytes(wav)
    print(i,t,clip.get('attempt'),round(len(wav)/48000,2),flush=True)
p.stdin.close()
assert p.wait()==0
