"""In-memory bridge for the approved local MLX trial. No server or model lookup."""
import os,sys
# Isolate library progress output, including native printf, from the pipe.
out=os.fdopen(os.dup(1),"wb")
os.dup2(2,1)
import json,base64,wave,io,re
from pathlib import Path
import numpy as np
import mlx.core as mx
from mlx_audio.tts.utils import load_model

root=Path(sys.argv[1]).resolve()
weights=root/"model" if (root/"model/config.json").is_file() else root
if not all((weights/f).is_file() for f in ("config.json","model.safetensors","speech_tokenizer/model.safetensors")):
    raise SystemExit(2)
model=load_model(str(weights))

TONE={
 "neutral":"A relaxed conversational tone, natural and grounded.",
 "soft":"Speak in a close, hushed, breathy whisper, as if afraid of being overheard.",
 "urgent":"Call out the warning in alarm, loud, quick and forceful.",
 "curious":"Genuinely curious, with a gentle rise on the question.",
 "somber":"Sad and restrained, nearly in tears, with slow, careful phrasing.",
 "bright":"Genuinely delighted, a warm smile in the voice."
}
# The installed MLX CustomVoice model processes one request at a time.
# Prime the acoustic sequence with the same short synthetic performance
# each time this preset returns. Only novel target codes are played.
ANCHOR = "I remember the way home."
references = {}
def anchored(speaker,profile,text,direction,cap,seed):
    prepare=model._prepare_generation_inputs
    decode=model.speech_tokenizer.decode
    key=(speaker,profile,direction)
    def generate(words,instruction,limit):
        mx.random.seed(seed)
        return list(model.generate_custom_voice(text=words,speaker=speaker,language="English",
            instruct=instruction,max_tokens=limit,temperature=.74,top_k=40,top_p=.93,verbose=False))
    try:
        if key not in references:
            def capture(codes):
                references[key]=codes
                return decode(codes)
            model.speech_tokenizer.decode=capture
            generate(ANCHOR,direction,96)
        ref=references[key]
        def prefill(**kwargs):
            kwargs["text"]=ANCHOR+" "+kwargs["text"]
            prompt,tail,pad=prepare(**kwargs)
            t=model.talker
            embedded=t.get_input_embeddings()(ref[:,:,0])
            for i in range(ref.shape[2]-1):
                embedded=embedded+t.code_predictor.codec_embedding[i](ref[:,:,i+1])
            return mx.concatenate([prompt,embedded+pad],axis=1),tail,pad
        def trim(codes):
            full=mx.concatenate([ref,codes],axis=1)
            audio,length=decode(full)
            cut=int(audio.shape[1]*ref.shape[1]/full.shape[1])
            return audio[:,cut:],length-cut
        model._prepare_generation_inputs=prefill
        model.speech_tokenizer.decode=trim
        return generate(text,direction,cap)
    finally:
        model._prepare_generation_inputs=prepare
        model.speech_tokenizer.decode=decode

def render(u,attempt=0):
    role=u['role']
    text=u['text'].strip()
    speaker=('Ryan','Vivian','Aiden','Serena','Uncle_Fu','Sohee','Eric','Ono_Anna','Dylan')[role]
    profile=int(u.get("profile") or 0)
    style=u['tone']
    if role:
        direction="Speak natural American English with clear diction, a warm conversational voice and understated emotion."
        if profile:
            colors=("low and resonant","light and clear","slightly gravelly","mellow and rounded","bright and forward","soft and airy")
            rhythms=("careful and deliberate","brisk and clipped","gentle and flowing","crisp and precise")
            direction += " Keep this character's voice "+colors[(profile-1)%len(colors)]+", with "+rhythms[((profile-1)//len(colors))%len(rhythms)]+" articulation."
        direction+=' Delivery: '+TONE[style]
        text=text.strip('“”"')
    else:
        direction="A seasoned audiobook narrator telling a friend a story in warm American English. Keep a fluid pace, varying the rhythm naturally, with subtle anticipation and understated emphasis."
        if style!='neutral' and len(text.split())>4:
            direction+=' Delivery: '+TONE[style]
    # A lone comma-ended reply often terminates immediately after the
    # reference. End it explicitly but keep the dialogue transition pause.
    if text.endswith(",") and (role == 0 or len(text.split()) <= 2):
        text=text[:-1]+"."
    if not text: raise ValueError('empty turn')
    # Stable per-turn seed also makes a seek independent of preceding turns.
    mx.random.seed(37 + role + 13*profile)
    chunks=[]
    cap=min(1000,65+len(text.split())*13+len(text)//3)
    if attempt==0:
        parts=anchored(speaker,profile,text,direction,cap,37+role+13*profile)
    elif attempt==1:
        # A sentence ending in the acoustic prompt can cause early EOS.
        # Retry with one fewer trailing codec frame before using stock MLX.
        key=(speaker,profile,direction)
        original=references[key]
        try:
            references[key]=original[:,:-1,:]
            parts=anchored(speaker,profile,text,direction,cap,37+role+13*profile)
        finally:
            references[key]=original
    else:
        parts=model.generate_custom_voice(text=text,speaker=speaker,language="English",instruct=direction,
            max_tokens=cap,temperature=.55,top_k=40,top_p=.93,verbose=False)
    for part in parts:
        sr=int(part.sample_rate)
        chunks.append(np.asarray(part.audio,dtype=np.float32).reshape(-1))
    if not chunks: raise ValueError("empty generation")
    y=np.concatenate(chunks)
    if len(y)<sr*0.12 or not np.isfinite(y).all(): raise ValueError('invalid signal')
    win=sr//100
    env=np.sqrt(np.mean(y[:len(y)//win*win].reshape(-1,win)**2,axis=1))
    live=np.flatnonzero(env>0.002)
    if not len(live): raise ValueError('silent speech')
    # Ignore isolated low-level noise well after the last strong frame.
    strong=np.flatnonzero(env>0.009)
    if len(strong):
        live=live[live<=strong[-1]+20]
    if attempt == 1 and len(strong):
        # A one-frame retry can leave a quiet trailing consonant from
        # the reference, then a long pause. Locate the first sustained
        # voiced onset after that fragment, leaving room for fricatives.
        peak=np.max(env)
        onsets=np.flatnonzero(env>max(0.009,peak*0.10))
        if len(onsets) and onsets[0]>=20:
            live=live[live>=onsets[0]-10]
        elif len(onsets):
            gaps=np.flatnonzero(np.diff(onsets)>20)
            if len(gaps) and onsets[gaps[0]]<9:
                live=live[live>=onsets[gaps[0]+1]-10]
    start=max(0,int(live[0])-5)
    end=min(len(env),int(live[-1])+8)
    y=y[start*win:end*win].copy()
    if len(y) < sr*max(.15,len(text.split())*.10): raise ValueError("short signal")
    audible=env[start:end]
    rms=np.sqrt(np.mean(np.square(audible[audible>0.004])))
    level=0.069 if style=='soft' else (0.092 if style=='urgent' else 0.079)
    y*=min(3.0,level/max(0.002,rms),0.94/np.max(np.abs(y)))
    fade=np.linspace(0,1,min(len(y)//2,sr//200))
    y[:len(fade)]*=fade
    y[-len(fade):]*=fade[::-1]
    pad=max(0,round(max(60,u['tailMS']-100)*sr/1000)-(end-int(live[-1]))*win)
    # MLX supplies samples but no word times. Budget duration by word and
    # punctuation, counting sustained silence as less speech than active frames.
    words=[x for x in text.split() if any(c.isalnum() for c in x)]
    def weight(w):
        letters=sum(c.isalnum() for c in w)
        return 1.6 + min(15,letters)**0.9 + (1.4 if re.search('[,:;.!?…]',w) else 0)
    cost=np.array([weight(w) for w in words])
    pos=(np.cumsum(cost)-cost)/cost.sum()
    timeline=np.cumsum(np.where(env[start:end]>0.005,1.0,0.32))
    marks=(np.searchsorted(timeline,pos*timeline[-1])*win/sr).tolist()
    buf=io.BytesIO()
    with wave.open(buf,"wb") as f:
        f.setparams((1,2,sr,0,'NONE','not compressed'))
        f.writeframes((y*32767).astype('<i2').tobytes()+bytes(2*pad))
    return dict(wav=base64.b64encode(buf.getvalue()).decode('ascii'),starts=marks,voice=speaker,attempt=attempt)

for line in sys.stdin.buffer:
    request=json.loads(line)
    for attempt in range(3):
        try:
            record=render(request,attempt)
            break
        except (ValueError,RuntimeError,IndexError,KeyError,AttributeError,TypeError):
            if attempt==2: raise
    out.write(json.dumps(record,separators=(',',':')).encode('ascii')+b'\n')
    out.flush()
