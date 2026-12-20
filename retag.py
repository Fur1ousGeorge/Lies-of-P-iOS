"""Make a separate iOS-targeted copy of each Mac Metal library. Never edit the Steam files."""
import sys, pathlib, struct, os, shutil, tempfile
src, dst = map(pathlib.Path,sys.argv[1:3])
if src.resolve()==dst.resolve() or not dst.resolve().is_relative_to((pathlib.Path(__file__).parent / 'build').resolve()): raise ValueError("Output must be in the build folder")
dst.mkdir(parents=True,exist_ok=True)
for p in src.glob(sys.argv[3] if len(sys.argv)>3 else '*.metallib'):
 with p.open('rb') as f:
  header=bytearray(f.read(88))
  if header[:6]!=b'MTLB\x01\x80' or struct.unpack_from('<Q',header,16)[0]!=p.stat().st_size: raise ValueError(p)
  header[5]=0
  with tempfile.NamedTemporaryFile(dir=dst,delete=False) as out:
   out.write(header); shutil.copyfileobj(f,out)
  os.replace(out.name,dst/p.name)
 print(p.name, p.stat().st_size)
