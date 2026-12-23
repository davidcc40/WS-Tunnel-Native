"""Comprobar el candidato sin abrir puertos ni tocar las interfaces TUN."""
import socket, ssl, subprocess, sys, pathlib
binary, folder, name = sys.argv[1:]
ctx = ssl.create_default_context(cafile=str(pathlib.Path(folder)/'server.crt'))
ctx.minimum_version = ssl.TLSVersion.TLSv1_3
for label,request in [
 ('original',f'GET wss://{name}/ HTTP/1.1\r\nHost: router-a.example\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n'),
 ('extra',f'GET wss://{name}/ HTTP/1.1\r\nHost: router-b.example\r\nConnection: Upgrade\r\nUpgrade: websocket\r\nX-Test: 1\r\n\r\n'),
 ('relativa','GET / HTTP/1.1\r\nupgrade: websocket\r\nHost: router-c.example\r\nX-Test: 1\r\nConnection: keep-alive, Upgrade\r\n\r\n'),
 ('estandar','GET / HTTP/1.1\r\nHost: router-d.example\r\nConnection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n'),
 ('invalida','GET / HTTP/1.1\r\nHost: router-e.example\r\n\r\n')]:
    print('Checking',label,flush=True)
    a,b = socket.socketpair()
    with a,b,subprocess.Popen([binary],cwd=folder,stdin=b,stderr=subprocess.PIPE) as proc:
        b.close()
        try:
            a.settimeout(5)
            with ctx.wrap_socket(a,server_hostname=name) as client:
                client.sendall(request.encode())
                data=b''
                while b'\r\n\r\n' not in data:
                    chunk=client.recv(4096)
                    if not chunk or len(data)>4096: raise RuntimeError('Incomplete response')
                    data+=chunk
                expected=b'HTTP/1.1 400 ' if label=='invalida' else b'HTTP/1.1 101 '
                if not data.startswith(expected):raise RuntimeError('Unexpected response')
                if label!='invalida' and b'Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=' not in data:
                    raise RuntimeError('Invalid Accept')
        finally:
            proc.terminate()
print('OK TLS 1.3, four HTTP 101 variants and HTTP 400 rejection')
