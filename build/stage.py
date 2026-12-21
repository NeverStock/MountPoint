import pathlib,tempfile,shutil
from pathlib import Path as P
b=P(__file__).resolve().parent
src=b.parent/'src'
s=b/'lab-source'
s.mkdir(exist_ok=True)
mp=tempfile.mkdtemp(dir='/private/tmp',prefix='MP-Dynamic-')
(b/'root.txt').write_text(mp)
for name in ['FinderVolume.cpp','Store.hpp','frontend.sh','FTPath.h','Places.h','tests/PlaceChecks.c','Volume.swift']:
 x=(src/name).read_text()
 if name in ['Places.h','Store.hpp']:x=x.replace('"/Volumes"',f'"{mp}"').replace('"/Volumes/MountPoint"',f'"{mp}/MountPoint"')
 if name=='Places.h':x=x.replace('retirePlace(s);\n        dispatch_release(exitEvent);','retirePlace(s);\n        dispatch_release(exitEvent);\n        exit(0);')
 if name=='Volume.swift':
  x=x.replace('static let sidebarPath="/Volumes/MountPoint"',f'static let sidebarPath="{mp}/MountPoint"').replace('let usePlace=paired','let usePlace=true')
  x=x.replace('                do {viewEnv["MP_SESSION_INODE"]', '''                let watcher=Process(),confirmation=Pipe()
                watcher.executableURL=helper.deletingLastPathComponent().appendingPathComponent("Watcher")
                watcher.arguments=[String(job.processIdentifier)]
                watcher.standardOutput=confirmation
                try! watcher.run()
                precondition(String(decoding:confirmation.fileHandleForReading.readData(ofLength:3),as:UTF8.self)=="OK\\n")
                do {viewEnv["MP_SESSION_INODE"]''')
 (s/P(name).name).write_text(x)
if not (s/'vendor').exists():(s/'vendor').symlink_to(src/'vendor')
