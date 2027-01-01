from pathlib import Path
import re,secrets
password=secrets.token_hex(8)
cfg={
'Engine.GameInfo':dict(GamePassword=password,AdminPassword=secrets.token_hex(16),MaxPlayers=1,MaxSpectators=0),
'Engine.GameReplicationInfo':dict(ServerName='VIX - Private Duel',ShortName='VIX'),
'Botpack.DeathMatchPlus':dict(MinPlayers=0,InitialBots=0,bTournament=False,bChangeLevels=False,FragLimit=20,TimeLimit=15,RestartWait=8),
'UWeb.WebServer':dict(bEnabled=False),
'IpServer.UdpServerUplink':dict(DoUplink=False),
}
# The dedicated server ships a leaner package list than the patch's
# client Default.ini. Prefer the same INI that ucc uses without ini=.
base = Path('UnrealTournament.ini')
if not base.is_file():
    base = Path('Default.ini')
s = base.read_text(encoding='latin1')

# A minimal 436 server lacks some bonus skins listed in client defaults.
# Keep installed packages and all search paths. Never edit the original INI.
installed = {p.stem.casefold() for folder in ('.', '../Textures', '../Sounds',
             '../Music', '../Maps', '../StaticMeshes') for p in Path(folder).glob('*')
             if p.suffix.lower() in {'.u', '.utx', '.uax', '.umx', '.unr', '.usx'}}
def keep_package(line):
    key, _, value = line.partition('=')
    if key.strip().lower() != 'serverpackages':
        return True
    name = value.split(';')[0].strip().strip('"')
    if name.casefold() in installed:
        return True
    print('Skipping unavailable server package', name)
    return False

s = '\n'.join(line for line in s.splitlines() if keep_package(line)) + '\n'
# Preserve repeated Paths and ServerPackages keys in UT's native INI format.
for sec,items in cfg.items():
    header='['+sec+']'
    m=re.search(r'(?im)^'+re.escape(header)+r'[ \t]*$',s)
    if not m:
        s+='\n'+header+'\n'
        start=len(s)
    else:
        start=m.end()+1
    end=s.find('\n[',start)
    if end<0: end=len(s)
    block=s[start:end].splitlines()
    block=[l for l in block if l.partition('=')[0].strip().lower() not in {k.lower() for k in items}]
    block.extend(f'{k}={v}' for k,v in items.items())
    s=s[:start]+'\n'.join(block)+'\n'+s[end:]
with open('VixServer.ini','x',encoding='latin1') as f: f.write(s)
