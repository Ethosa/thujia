# Thujia CSQTT sidecar

Vendored from [amurcanov/csqtt](https://github.com/amurcanov/csqtt) (`rust-client` + `shared`).

License: **PolyForm Noncommercial 1.0.0** — personal / noncommercial builds only.

Thujia patches:

- `--socks 127.0.0.1:10815` — virtual TUN + SOCKS5 (TCP only) for Android hev and desktop sing-box wrap
- `--tun-uds` remains available on Unix; Thujia does not use it (Honor needs hev, desktop needs SOCKS)

Do not vendor `rust-server` or the Compose Android UI.
