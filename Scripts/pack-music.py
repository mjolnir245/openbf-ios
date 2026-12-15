"""Build the mobile pack atomically, keeping shared offsets and all nonmusic bytes."""
import concurrent.futures, hashlib, os, re, struct, subprocess, tempfile
from pathlib import Path

os.chdir(Path(__file__).resolve().parents[1])
source = Path('.build/source.pak')
dest = Path('.build/Mobile/openbf.pak')
cache = dest.parent / 'opus128'
cache.mkdir(parents=True, exist_ok=True)
stamp = dest.with_suffix('.stamp')
info = source.stat()
cache_key = repr((info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns,
            hashlib.sha256(Path(__file__).read_bytes()).hexdigest()))
if dest.exists() and stamp.exists() and stamp.read_text() == cache_key + str(dest.stat().st_size):
    raise SystemExit(0)
f = source.open('rb')
f.seek(-32, 2)
magic, base, index, length = struct.unpack('<8sQQQ', f.read())
if magic != b'OPENBFPK' or base != 0:
    raise ValueError('Expected standalone OpenBF archive')
f.seek(index)
def read(fmt):
    return struct.unpack('<'+fmt, f.read(struct.calcsize('<'+fmt)))
paths = {}
for _ in range(read('I')[0]):
    name = f.read(read('H')[0]).decode()
    paths[name] = read('QQ')

def data(name):
    start, size = paths[name]
    raw = os.pread(f.fileno(), size % (1<<62), start)
    if len(raw) != size % (1<<62):
        raise ValueError(name)
    if size >> 63:
        return subprocess.check_output(['zstd','-qd'], input=raw[4:])
    return raw

bodies = {p for p in paths if '/music/' in p and p.endswith('.bin')}
tracks = {p for p in paths if '/music_restored/' in p and p.endswith('.flac')}
found, used = set(), set()
cues = []
for p in paths:
    if not p.endswith(('/global.ron','/streams.ron')):
        continue
    for s in data(p).decode().split('name_hash: ')[1:]:
        if 'baked: false' not in s:
            continue
        src = re.search('source: "([^"]+)',s)[1].rsplit('.',1)[0].lower()
        offset = int(re.search(r'data_offset: (\d+)',s)[1])
        stem = f"{p.rsplit('/',1)[0]}/music/{src}_{offset:x}"
        if stem+'.bin' not in bodies:
            continue
        found.add(stem+'.bin')
        for seg in s.split(' id: ')[1:]:
            key = '%08x_%08x_%x.flac' % (int(s.split(',')[0]), int(seg.split(',')[0]), int(re.search(r'offset: (\d+)',seg)[1]))
            name = stem.replace('/music/', '/music_restored/')+'/'+key
            if name not in tracks or not re.search(r'restored_bytes: [1-9]',seg):
                raise ValueError('Missing restored cue '+name)
            used.add(name)
            def field(text, key, default=0):
                match = re.search(r'\b'+key+r': (\d+)', text)
                return int(match[1]) if match else default
            cues.append(' '.join(map(str, [name[:-5]+'.opus', field(seg,'size'),
                field(s,'format'), field(s,'channels'), field(s,'substreams',1),
                field(seg,'frequency'), field(seg,'frames')])))
if not used or found != bodies or used != tracks:
    raise ValueError('Unexpected music index coverage')

def encode(p):
    raw = data(p)
    target = cache / (hashlib.sha256(raw).hexdigest()+'.opus')
    if not target.exists():
        encoded = subprocess.check_output(['ffmpeg','-v','error','-xerror','-i','pipe:0',
            '-map_metadata','-1','-ar','48000','-ac','2','-c:a','libopus','-b:a','128k',
            '-frame_duration','20','-application','audio','-f','ogg','pipe:1'],input=raw)
        with tempfile.NamedTemporaryFile(dir=cache,delete=False) as tmp:
            tmp.write(encoded)
        os.replace(tmp.name,target)
    meta = int.from_bytes(raw[18:26],'big')
    expected = round((meta % (1<<36))*48000/(meta>>44))
    encoded = target.read_bytes()
    last = encoded.rfind(b'OggS')
    frames = struct.unpack_from('<Q',encoded,last+6)[0] - struct.unpack_from('<H',encoded,encoded.index(b'OpusHead')+10)[0]
    if abs(expected-frames)>1:
        raise ValueError((p,frames,expected))
    return paths[p],target

jobs = {paths[p]:p for p in sorted(tracks)}
with concurrent.futures.ThreadPoolExecutor(5) as pool:
    converted = {}
    for i,(key,target) in enumerate(pool.map(encode,jobs.values()),1):
        converted[key] = target
        if i%20 == 0:
            print('Encoded',i,'of',len(jobs),flush=True)

with tempfile.NamedTemporaryFile(dir=dest.parent,delete=False) as out:
    offsets, entries = {}, []
    for p,key in paths.items():
        if p in bodies:
            continue
        music = p in tracks
        identity = (key,music)
        if identity not in offsets:
            start = out.tell()
            raw = converted[key].read_bytes() if music else os.pread(f.fileno(),key[1]%(1<<62),key[0])
            if not music and len(raw) != key[1]%(1<<62):
                raise IOError(p)
            out.write(raw)
            offsets[identity] = start,len(raw) if music else key[1]
        name = (p[:-5]+'.opus' if music else p).encode()
        entries.append(struct.pack('<H',len(name))+name+struct.pack('<QQ',*offsets[identity]))
    start = out.tell()
    out.write(struct.pack('<I',len(entries)))
    out.writelines(entries)
    out.write(struct.pack('<8sQQQ',magic,0,start,out.tell()-start))
(dest.parent/'cues.txt').write_text('\n'.join(cues)+'\n')
stamp.unlink(missing_ok=True)
os.replace(out.name,dest)
stamp.write_text(cache_key + str(dest.stat().st_size))
print(len(used),'cues;',len(found),'fallbacks removed;',dest.stat().st_size,'bytes')
