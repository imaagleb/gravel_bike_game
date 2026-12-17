"""Download Poly Haven CC0 glTF assets, then use Blender to split and simplify rocks."""
import json, pathlib, urllib.request, subprocess, sys
root = pathlib.Path(__file__).resolve().parents[1]
out = root / "godot/models/shore_rocks"
out.mkdir(parents=True, exist_ok=True)
def fetch(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent":"GraveloopAssetInstaller/1.0"}), timeout=120).read()
def download(entry, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(fetch(entry["url"]))
for idx in (1,2):
    name = f"rock_moss_set_{idx:02d}"
    data = json.loads(fetch("https://api.polyhaven.com/files/"+name))
    entry = data["gltf"]["1k"]["gltf"]
    folder = out / "source" / name
    model = folder / (name+".gltf")
    download(entry, model)
    for rel, dep in entry.get("include",{}).items():
        download(dep, folder / rel)
    subprocess.run([sys.argv[1] if len(sys.argv)>1 else "blender","-b","-t","2","--python",str(root/"tools/split_shore_rocks.py"),"--",str(model),str(out),str((idx-1)*6)],check=True)
(out/"SOURCE.txt").write_text("Poly Haven / Kless Gyzen / Rock Moss Set 01 and 02 / CC0\nhttps://polyhaven.com/\n")
