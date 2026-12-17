# Connect phones to the Windows server

PhoneStock keeps data on each phone and synchronizes through the FastAPI service on the Dell when it is online. No phone connects directly to PostgreSQL.

1. On the Dell, start Docker Desktop and wait for its engine to run.
2. Double-click `Start-PhoneStock.bat` in the extracted project folder. Wait for the script to report a healthy API and display active IPv4 addresses.
3. In Windows PowerShell, the address can also be found with `Get-NetIPAddress -AddressFamily IPv4`. Choose the active shop Wi-Fi adapter, not loopback or a `169.254.*` address. Reserve it in the router's DHCP settings if possible.
4. Connect the Dell and both phones to the same trusted Wi-Fi. In Windows Defender Firewall, allow inbound TCP 8000 on the Private profile only. Never port-forward 8000 or expose PostgreSQL port 5432.
5. On each phone, enter `http://<Dell-Wi-Fi-address>:8000` on sign-in, or save it under **More → Settings → Server address**. Replace the angle-bracket text with the numeric address printed by the start script. Save and check connectivity.
6. Register the first user with the one-time `BOOTSTRAP_CODE` from the Dell's private `backend\.env`. The owner then creates the store and invitation for the second user. Do not share server secrets as the second user's invite.
7. Use **More → Sync status** to synchronize. Local changes remain queued if the server is offline; retry sync after starting the server. Offline edits on both phones can conflict, and the app may require review after reconnecting.

The address is stored in each app, so the source code does not need editing. If the router changes the Dell's address, update the saved address on both phones. Use only a trusted LAN for HTTP. For access away from the shop, use a private encrypted VPN such as Tailscale or WireGuard and the Dell's VPN address; do not open router ports to the public internet.

The workflow currently requires manual sync or a sync-page connectivity event; do not assume continuous background synchronization. Full two-phone physical end-to-end operation has not been verified in this workspace.
