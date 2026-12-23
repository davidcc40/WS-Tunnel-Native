"""Prueba de integración en loopback. Los sockets de datagramas simulan TUN."""
import json
import os
from pathlib import Path
import select
import socket
import subprocess as sp
import sys

base = Path(sys.argv[1]).resolve()
name = 'vpn.example.org'
keys = base / 'keys'
keys.mkdir()
processes = []
links = []

def launch(router, listener):
    folder = base / str(router)
    folder.mkdir()
    secret = os.urandom(32)
    (folder / 'secret').write_bytes(secret)
    if router != 3:
        (keys / str(router)).write_bytes(secret)
    profile = dict(host=name, sni=name, port=8443)
    (folder / 'profile.json').write_text(json.dumps(profile))
    local, client_fd = socket.socketpair(type=socket.SOCK_DGRAM)
    remote, server_fd = socket.socketpair(type=socket.SOCK_DGRAM)
    env = dict(os.environ, WN_ID=str(router), NATIVE_JSON='profile.json',
               NATIVE_SOURCE='127.0.0.1', WSTUN_WAN_IP='127.0.0.1')
    with client_fd:
        client = sp.Popen([base / 'client-test', 'client', 'lo', '8443',
                           '../server.crt', name, '/', name, 'ws'], cwd=folder,
                          pass_fds=(client_fd.fileno(),),
                          env=dict(env, MOCK_FD=str(client_fd.fileno())))
        processes.append(client)
    conn, _ = listener.accept()
    with conn, server_fd:
        server = sp.Popen([base / 'server-test'], stdin=conn, cwd=base,
                          pass_fds=(server_fd.fileno(),),
                          env=dict(os.environ, MOCK_FD=str(server_fd.fileno())))
        processes.append(server)
    if router == 3:
        assert server.wait(6) != 0 and client.wait(6) != 0
        print('Secret desconocido rechazado')
        local.close()
        remote.close()
        return
    local.settimeout(5)
    remote.settimeout(5)
    links.append((router, local, remote))

def exchange(router, local, remote):
    for proto, body in [(1, bytes([8])+bytes(7)),
                        (6, bytes.fromhex('1000005000000000000000005002000100000000')),
                        (17, bytes.fromhex('1000003500080000'))]:
        header = bytes([69,0,0,20+len(body),0,0,0,0,64,proto,0,0,10,90,router,2])
        packet = header + bytes([10,90,router,1]) + body
        reply = packet[:12] + packet[16:20] + packet[12:16] + (bytes(8) if proto == 1 else body)
        local.send(packet)
        if router == 1 or proto == 1:
            assert remote.recv(1500) == packet
            remote.send(reply)
            assert local.recv(1500) == reply
        else:
            assert not select.select([remote], [], [], .2)[0]
        local.send(header + bytes([10,90,3,2]) + body)
        assert not select.select([remote], [], [], .15)[0]
    print('OK router', router)

try:
    with socket.socket() as listener:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(('127.0.0.1', 8443))
        listener.listen()
        listener.settimeout(6)
        for index in (1,2,3):
            launch(index, listener)
        for link in links:
            exchange(*link)
finally:
    for process in processes:
        process.terminate()
    for process in processes:
        process.wait(5)
    for _, local, remote in links:
        local.close()
        remote.close()
