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
s=Path('Default.ini').read_text(encoding='latin1')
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
