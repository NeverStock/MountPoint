import tempfile,os,time,subprocess as sp,sys
from pathlib import Path as P
module="/Applications/fuse-t.app/Contents/Extensions/FskitSrvModule.appex"
os.environ["MP_FSKIT_EXTENSION"]=module if P(module).exists() else str(P.home())+"/Applications/MountPoint Lab"+module[len("/Applications"):]
with tempfile.TemporaryDirectory(dir='/private/tmp',prefix='MP-Check-') as td:
 root=P(td);b=root/'raw';b.mkdir();p=root/'MP-Event-QA';p.mkdir()
 d=b/'dir';d.mkdir()
 for j in range(271):(d/str(j)).touch()
 proc=sp.Popen(['./local',b,p])
 try:
  for _ in range(80):
   if p.is_mount():break
   time.sleep(.1)
  assert p.is_mount()
  fd=os.open(p/'dir',os.O_RDONLY|os.O_DIRECTORY)
  print('LIST',len(os.listdir(fd)),file=sys.stderr)
  os.close(fd)
  print('CLOSE PASS',file=sys.stderr)
 finally:
  if p.is_mount():sp.run(['/sbin/umount',p],check=True)
  assert proc.wait(5)==0
