# Security and limits

Use only authorized networks and endpoints. This is a custom protocol without an independent security audit. The public server enforces TLS 1.3, checks SNI, handles an HTTP upgrade and authenticates each router with a 32-byte secret. HTTP 101 alone is not proof of authentication.

- Each router shares its identity with its LAN. The panel creates IDs 2–32. **ID 1 is privileged.** The legacy network rules allow TCP and UDP to reachable VPS services for this ID. Only use it on fully trusted networks. Check the VPS firewall before deployment.
- The tunnel accepts selected IPv4 TCP, UDP and ICMP traffic. Private networks, fragments and some packet types are restricted. It does not provide general site-to-site routing. LAN IPv4 can fall back to WAN. Router-originated traffic, DNS and IPv6 need separate policies.
- Use SSH or another authenticated private channel for profiles. Keep each secret unique and protect all exports. Removing an account cannot erase copies on other devices. Rotate a compromised credential by revoking the account and provisioning a new one.
- The installer generates a self-signed leaf certificate valid for 730 days. Protect /etc/wnmulti/server.key. Plan certificate replacement and redistribution to all routers before expiry. The B310 profile can also trust public CAs through ca-bundle.pem. Check device clocks.
- Keep 18443 private. Allow only the required public ports. Forwarding, NAT and automatic reboot policies can affect other services. Use local recovery access on routers. Disable B310 reboot recovery before planned outages.
- Send sensitive reports privately to the repository owner. Remove domains, addresses, keys and profile details from screenshots and public issues. Never upload a deployed installation.
