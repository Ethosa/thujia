// SPDX-FileCopyrightText: 2026 Thujia
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// Thujia patch: local SOCKS5 over a virtual TUN so Windows/Linux/Android
// can wrap the CSQTT dataplane (sing-box TUN or hev). `--tun-uds` remains.

use crate::{
    dispatcher::{Dispatcher, FastPathScheduler, PacketReceiver},
    flow_frame::FlowSequencer,
    packet::PacketPool,
    stats::Stats,
};
use anyhow::{Context, Result, bail};
use smoltcp::{
    iface::{Config, Interface, SocketHandle, SocketSet},
    phy::{Device, DeviceCapabilities, Medium, RxToken, TxToken},
    socket::tcp::{Socket as TcpSocket, SocketBuffer},
    time::Instant as SmolInstant,
    wire::{HardwareAddress, IpAddress, IpCidr, Ipv4Address},
};
use std::{
    collections::{HashMap, VecDeque},
    net::{Ipv4Addr, SocketAddr},
    sync::{
        Arc,
        atomic::Ordering,
    },
    time::Instant,
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{TcpListener, TcpStream},
    sync::mpsc,
};
use tokio_util::sync::CancellationToken;

const LOCAL_V4: Ipv4Addr = Ipv4Addr::new(10, 88, 0, 2);
const MTU: usize = 1280;
const TCP_BUF: usize = 32 * 1024;

struct ChannelDevice {
    rx: VecDeque<Vec<u8>>,
    tx: VecDeque<Vec<u8>>,
}

impl Device for ChannelDevice {
    type RxToken<'a> = ChannelRxToken;
    type TxToken<'a> = ChannelTxToken<'a>;

    fn receive(
        &mut self,
        _timestamp: SmolInstant,
    ) -> Option<(Self::RxToken<'_>, Self::TxToken<'_>)> {
        let packet = self.rx.pop_front()?;
        Some((
            ChannelRxToken { packet },
            ChannelTxToken { tx: &mut self.tx },
        ))
    }

    fn transmit(&mut self, _timestamp: SmolInstant) -> Option<Self::TxToken<'_>> {
        Some(ChannelTxToken { tx: &mut self.tx })
    }

    fn capabilities(&self) -> DeviceCapabilities {
        let mut caps = DeviceCapabilities::default();
        caps.medium = Medium::Ip;
        caps.max_transmission_unit = MTU;
        caps.max_burst_size = Some(32);
        caps
    }
}

struct ChannelRxToken {
    packet: Vec<u8>,
}

impl RxToken for ChannelRxToken {
    fn consume<R, F>(mut self, f: F) -> R
    where
        F: FnOnce(&mut [u8]) -> R,
    {
        f(&mut self.packet)
    }
}

struct ChannelTxToken<'a> {
    tx: &'a mut VecDeque<Vec<u8>>,
}

impl TxToken for ChannelTxToken<'_> {
    fn consume<R, F>(self, len: usize, f: F) -> R
    where
        F: FnOnce(&mut [u8]) -> R,
    {
        let mut buf = vec![0u8; len];
        let result = f(&mut buf);
        self.tx.push_back(buf);
        result
    }
}

struct TcpBridge {
    stream: TcpStream,
    write_buf: Vec<u8>,
    closing: bool,
}

fn v4_addr(addr: Ipv4Addr) -> Ipv4Address {
    let o = addr.octets();
    Ipv4Address::new(o[0], o[1], o[2], o[3])
}

pub async fn run(
    listen: SocketAddr,
    dispatcher: Arc<Dispatcher>,
    pool: Arc<PacketPool>,
    stats: Arc<Stats>,
    latency: PacketReceiver,
    priority: PacketReceiver,
    bulk: PacketReceiver,
    cancel: CancellationToken,
) -> Result<()> {
    let listener = TcpListener::bind(listen)
        .await
        .with_context(|| format!("CSQTT SOCKS bind {listen}"))?;
    crate::log_error!("[КЛИЕНТ] SOCKS5 слушает {listen}");

    let mut config = Config::new(HardwareAddress::Ip);
    config.random_seed = Instant::now().elapsed().as_nanos() as u64;
    let mut device = ChannelDevice {
        rx: VecDeque::with_capacity(64),
        tx: VecDeque::with_capacity(64),
    };
    let mut iface = Interface::new(config, &mut device, SmolInstant::from_micros(0));
    iface.update_ip_addrs(|addrs| {
        let _ = addrs.push(IpCidr::new(IpAddress::Ipv4(v4_addr(LOCAL_V4)), 24));
    });

    let mut sockets = SocketSet::new(Vec::new());
    let mut bridges: HashMap<SocketHandle, TcpBridge> = HashMap::new();
    let mut scheduler = FastPathScheduler::new();
    let mut sequences = FlowSequencer::new();
    let mut reorder = crate::dispatcher::ReturnReorder::new();
    let (pending_tx, mut pending_rx) = mpsc::channel::<(TcpStream, SocketAddr)>(32);
    let accept_cancel = cancel.clone();
    tokio::spawn(async move {
        loop {
            tokio::select! {
                _ = accept_cancel.cancelled() => return,
                accepted = listener.accept() => {
                    let Ok((stream, _)) = accepted else {
                        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                        continue;
                    };
                    let tx = pending_tx.clone();
                    tokio::spawn(async move {
                        match socks_handshake(stream).await {
                            Ok(Some(pair)) => {
                                let _ = tx.send(pair).await;
                            }
                            Ok(None) => {}
                            Err(error) => {
                                crate::log_error!("[SOCKS] handshake: {error:#}");
                            }
                        }
                    });
                }
            }
        }
    });

    let mut next_local_port: u16 = 40000;
    let started = Instant::now();
    loop {
        if cancel.is_cancelled() {
            return Ok(());
        }

        while let Ok((stream, dest)) = pending_rx.try_recv() {
            let SocketAddr::V4(v4) = dest else {
                continue;
            };
            let rx = SocketBuffer::new(vec![0; TCP_BUF]);
            let tx = SocketBuffer::new(vec![0; TCP_BUF]);
            let mut socket = TcpSocket::new(rx, tx);
            socket.set_nagle_enabled(false);
            let local_port = next_local_port;
            next_local_port = next_local_port.wrapping_add(1).max(40000);
            if socket
                .connect(
                    iface.context(),
                    (v4_addr(*v4.ip()), v4.port()),
                    (v4_addr(LOCAL_V4), local_port),
                )
                .is_err()
            {
                crate::log_error!("[SOCKS] connect {} failed", dest);
                continue;
            }
            let handle = sockets.add(socket);
            bridges.insert(
                handle,
                TcpBridge {
                    stream,
                    write_buf: Vec::new(),
                    closing: false,
                },
            );
        }

        drain_returns(&mut reorder, &latency, &priority, &bulk, &mut device, &stats);

        let now = SmolInstant::from_micros(started.elapsed().as_micros() as i64);
        iface.poll(now, &mut device, &mut sockets);

        while let Some(ip) = device.tx.pop_front() {
            dispatcher.ingest_ip_bytes(&mut scheduler, &mut sequences, &pool, &stats, &ip);
        }

        let mut drop_handles = Vec::new();
        for handle in bridges.keys().copied().collect::<Vec<_>>() {
            let Some(bridge) = bridges.get_mut(&handle) else {
                continue;
            };
            let socket = sockets.get_mut::<TcpSocket>(handle);
            if socket.can_recv() {
                let mut failed = false;
                let _ = socket.recv(|data| {
                    if data.is_empty() {
                        return (0, ());
                    }
                    bridge.write_buf.extend_from_slice(data);
                    (data.len(), ())
                })
                .map_err(|_| {
                    failed = true;
                });
                if failed {
                    drop_handles.push(handle);
                    continue;
                }
            }
            if !bridge.write_buf.is_empty() {
                match bridge.stream.try_write(&bridge.write_buf) {
                    Ok(0) => {
                        drop_handles.push(handle);
                        continue;
                    }
                    Ok(n) => {
                        bridge.write_buf.drain(..n);
                    }
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {}
                    Err(_) => {
                        drop_handles.push(handle);
                        continue;
                    }
                }
            }
            if socket.can_send() && !bridge.closing {
                let mut tmp = [0u8; 4096];
                match bridge.stream.try_read(&mut tmp) {
                    Ok(0) => {
                        socket.close();
                        bridge.closing = true;
                    }
                    Ok(n) => {
                        let _ = socket.send_slice(&tmp[..n]);
                    }
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {}
                    Err(_) => {
                        socket.close();
                        bridge.closing = true;
                    }
                }
            }
            if !socket.is_active() && bridge.write_buf.is_empty() {
                drop_handles.push(handle);
            }
        }
        for handle in drop_handles {
            if let Some(bridge) = bridges.remove(&handle) {
                drop(bridge.stream);
            }
            sockets.remove(handle);
        }

        tokio::select! {
            _ = cancel.cancelled() => return Ok(()),
            _ = tokio::time::sleep(std::time::Duration::from_millis(1)) => {}
        }
    }
}

fn drain_returns(
    reorder: &mut crate::dispatcher::ReturnReorder,
    latency: &PacketReceiver,
    priority: &PacketReceiver,
    bulk: &PacketReceiver,
    device: &mut ChannelDevice,
    stats: &Stats,
) {
    loop {
        if let Some(packet) = reorder.pop() {
            stats
                .total_bytes_down
                .fetch_add(packet.len() as i64, Ordering::Relaxed);
            device.rx.push_back(packet.as_slice().to_vec());
            if device.rx.len() >= 32 {
                return;
            }
            continue;
        }
        let Some(packet) = latency
            .try_recv()
            .or_else(|| priority.try_recv())
            .or_else(|| bulk.try_recv())
        else {
            return;
        };
        reorder.push(packet);
    }
}

async fn socks_handshake(mut stream: TcpStream) -> Result<Option<(TcpStream, SocketAddr)>> {
    stream.set_nodelay(true).ok();
    let mut buf = [0u8; 262];
    stream.read_exact(&mut buf[..2]).await?;
    if buf[0] != 0x05 {
        bail!("not SOCKS5");
    }
    let nmethods = buf[1] as usize;
    if nmethods == 0 || nmethods > 255 {
        bail!("bad method count");
    }
    stream.read_exact(&mut buf[..nmethods]).await?;
    stream.write_all(&[0x05, 0x00]).await?;

    stream.read_exact(&mut buf[..4]).await?;
    if buf[0] != 0x05 || buf[1] != 0x01 {
        stream
            .write_all(&[0x05, 0x07, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
            .await?;
        return Ok(None);
    }
    let dest = match buf[3] {
        0x01 => {
            stream.read_exact(&mut buf[..6]).await?;
            let ip = Ipv4Addr::new(buf[0], buf[1], buf[2], buf[3]);
            let port = u16::from_be_bytes([buf[4], buf[5]]);
            SocketAddr::from((ip, port))
        }
        0x03 => {
            stream.read_exact(&mut buf[..1]).await?;
            let len = buf[0] as usize;
            stream.read_exact(&mut buf[..len + 2]).await?;
            let host = String::from_utf8_lossy(&buf[..len]).into_owned();
            let port = u16::from_be_bytes([buf[len], buf[len + 1]]);
            let resolved = tokio::net::lookup_host((host.as_str(), port))
                .await
                .ok()
                .and_then(|mut addrs| addrs.find(SocketAddr::is_ipv4));
            match resolved {
                Some(addr) => addr,
                None => {
                    stream
                        .write_all(&[0x05, 0x04, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
                        .await?;
                    return Ok(None);
                }
            }
        }
        _ => {
            stream
                .write_all(&[0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
                .await?;
            return Ok(None);
        }
    };
    let SocketAddr::V4(v4) = dest else {
        stream
            .write_all(&[0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
            .await?;
        return Ok(None);
    };
    let ip = v4.ip().octets();
    let port = v4.port().to_be_bytes();
    stream
        .write_all(&[
            0x05, 0x00, 0x00, 0x01, ip[0], ip[1], ip[2], ip[3], port[0], port[1],
        ])
        .await?;
    Ok(Some((stream, dest)))
}
