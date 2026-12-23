"""Exercise the timer on a fake clock without changing mounts or rebooting."""
import tempfile, subprocess
from pathlib import Path
source=Path('b310/auto/operador.sh').read_text()
for elapsed,ok in ((3999,True),(4000,True),(4001,False),(None,False)):
    with tempfile.TemporaryDirectory() as t:
        d=Path(t)
        s=source.replace('/online/b310/auto',t).replace('/dev/',t+'/').replace('/proc/uptime',t+'/clock').replace('/proc/mounts',t+'/mounts').replace('/system/bin/busybox',t+'/bb')
        s=s.replace('/system/bin/reboot || "$bb" reboot','touch "$dir/requested";exit 0')
        assert '/system/bin/reboot' not in s and '"$bb" reboot' not in s
        (d/'operador.sh').write_text(s)
        (d/'bb').write_text('#!/bin/sh\ncase "$1" in sync) exit 0;; sleep) exit 1;; *) exec "$@";; esac\n')
        (d/'bb').chmod(0o700)
        (d/'clock').write_text('50.01 0\n')
        (d/'mounts').write_text('dev /system ext4 ro,relatime 0 0\n')
        (d/'.wn43-inicio').write_text('1000\n')
        if elapsed is not None: (d/'.wn43-exito').write_text(str(1000+elapsed)+'\n')
        subprocess.run(['sh',d/'operador.sh','vigilar'],timeout=3,check=True)
        assert (d/'requested').exists()!=ok
print('OK B310 boot timer')
