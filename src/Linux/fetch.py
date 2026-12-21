# SPDX-License-Identifier: GPL-2.0-or-later
# Pinned from Alpine's signed v3.25 aarch64 repository index. No APK scripts run.
import os,concurrent.futures,hashlib,json,subprocess
from pathlib import Path
packages=json.loads((Path(__file__).parent/'packages.json').read_text())
Path('apks').mkdir(exist_ok=True)
Path('root').mkdir(exist_ok=True)
def fetch(name):
    dest=Path('apks')/name
    if not dest.exists():
        if os.environ.get("MP_OFFLINE")=="1":raise FileNotFoundError(dest)
        subprocess.run(['curl','--proto','=https','--proto-redir','=https','--retry','3','-fsSL','--max-time','240','https://dl-cdn.alpinelinux.org/alpine/v3.25/main/aarch64/'+name,'-o',str(dest)],check=True)
    if hashlib.sha256(dest.read_bytes()).hexdigest()!=packages[name][0]:raise ValueError(name)
    return str(dest)
with concurrent.futures.ThreadPoolExecutor(4) as pool:
    for f in pool.map(fetch,packages):
        subprocess.run(['tar','-xf',f,'-C','root','--exclude','.SIGN*','--exclude','.*'],check=True)
