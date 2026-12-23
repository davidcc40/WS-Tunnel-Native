"""Pruebas aisladas con contadores, perfiles y servicio simulados."""
import tempfile, types, os, ast, subprocess, sys
from pathlib import Path
p=types.ModuleType('panel')
src=Path(__file__).with_name('wstunnel').read_text()
ast.parse(src,feature_version=8)
exec(compile(src,'panel','exec'),p.__dict__)
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    p.ROOT=root/'data';p.KEYS=root/'keys';p.KEYS.mkdir()
    p.BOOT=root/'boot';p.BOOT.write_text('uuid')
    p.NET=root/'net';p.CA=root/'ca';p.CA.write_text('CA')
    p.month=lambda:'2026-12'
    p.init()
    def device(i):
        d=p.NET/f'wnr{i}'
        (d/'statistics').mkdir(parents=True)
        (d/'carrier').write_text('0')
        (d/'ifindex').write_text('7')
        return d
    def count(d,a,b):
        (d/'statistics/rx_bytes').write_text(str(a))
        (d/'statistics/tx_bytes').write_text(str(b))
    for i in (1,2):
        (p.KEYS/str(i)).write_bytes(os.urandom(32))
        count(device(i),500,800)
    with p.locked(): assert len(p.rows())==2
    d=p.NET/'wnr2'
    assert not p.online(2)
    (d/'carrier').write_text('1')
    assert p.online(2)
    count(d,700,1500)
    p.sample();p.sample()
    p.month=lambda:'2027-01'
    count(d,900,1800);p.sample()
    p.BOOT.write_text('uuid2');count(d,5,10);p.sample()
    assert [tuple(r) for r in p.db.execute('select month,up,down from traffic where uid=2 order by month')]==[('2026-12',200,700),('2027-01',205,310)]
    for n in ('../../tmp','23','router-3','a b'):
        try:p.namecheck(n)
        except ValueError:continue
        raise AssertionError(n)
    folder=root/'perfil';folder.mkdir()
    (folder/'secret').write_bytes((p.KEYS/'2').read_bytes())
    (folder/'server.crt').write_text('CERT')
    (folder/'conexion.conf').write_text('DOMINIO=vpn.example.org\nID=2\n')
    p.profile(folder,2,'edge.example.org')
    assert b'\\r\\n' in (folder/'absoluto.json').read_bytes()
    if len(sys.argv)>1:
        subprocess.run([sys.argv[1],'comparar',str(folder/'absoluto.json'),'vpn.example.org','edge.example.org'],check=True)
    (p.KEYS/'2').unlink();p.sample()
    (p.KEYS/'2').write_bytes(os.urandom(32));p.sample()
    assert p.rows()[1]['uid']!=2 and len(p.rows())==2
    assert p.db.execute('select count(*) from traffic where uid=2').fetchone()[0]==2
    print('OK · Importación, estado TUN, meses, reinicio, perfil V1, nombres y reutilización de ID')
    import io,contextlib
    assert p.oldest('2027-01')=='2025-02'
    p.db.executemany('INSERT INTO traffic VALUES(1,?,100,300)',[('2025-01',),('2025-02',),('2025-05',)])
    out=io.StringIO()
    with contextlib.redirect_stdout(out): p.metrics()
    s=out.getvalue()
    assert s.index('2027-01')<s.index('2026-12')<s.index('2025-05')<s.index('2025-02')
    assert not p.db.execute("SELECT * FROM traffic WHERE month='2025-01'").fetchone()
    print('OK · Retención de 24 meses y vista automática')
