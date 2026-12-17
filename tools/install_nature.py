import sys, zipfile, json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
target=root/'godot/models/nature_megakit'
if len(sys.argv)!=2: sys.exit('Usage: python tools/install_nature.py "archive.zip"')
names=[f'{kind}_{i}' for kind in ('Pine','CommonTree') for i in range(1,6)]+['Grass_Common_Short','Grass_Common_Tall','Grass_Wispy_Short','Grass_Wispy_Tall','Bush_Common','Bush_Common_Flowers','Fern_1','Clover_1','Clover_2','Flower_3_Group','Flower_4_Group']
with zipfile.ZipFile(sys.argv[1]) as z:
 files=set()
 for name in names:
  path=name+'.gltf'; j=json.loads(z.read('glTF/'+path)); files.add(path)
  files.update(x['uri'] for k in ('images','buffers') for x in j.get(k,[]) if 'uri' in x)
 target.mkdir(parents=True,exist_ok=True)
 for f in sorted(files):
  if Path(f).name!=f: raise ValueError(f)
  (target/f).write_bytes(z.read('glTF/'+f))
(target/'SOURCE.txt').write_text('Stylized Nature MegaKit Standard by Quaternius. CC0. https://quaternius.com/packs/stylizednaturemegakit.html\n',encoding='utf-8')
print(f'Imported {len(names)} models. Open Godot to import resources.')
