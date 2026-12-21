import plistlib,subprocess,sys
from pathlib import Path
root,file=sys.argv[1:]
subprocess.run(['pkgbuild','--analyze','--root',root,file],check=True)
info=plistlib.loads(Path(file).read_bytes())
def fix(items):
    for item in items:
        item.update(BundleIsRelocatable=False,BundleIsVersionChecked=True,BundleHasStrictIdentifier=True,BundleOverwriteAction='upgrade')
        fix(item.get('ChildBundles',[]))
if not info:raise ValueError('Missing application bundle')
fix(info)
Path(file).write_bytes(plistlib.dumps(info))
