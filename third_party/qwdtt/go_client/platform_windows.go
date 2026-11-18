//go:build windows

package main

import (
	"fmt"
	"net"
	"os"
)

func listenUDP(addr string) (net.PacketConn, error) {
	return net.ListenPacket("udp", addr)
}

func recvTunFD(string) (*os.File, error) {
	return nil, fmt.Errorf("TUN file-descriptor transfer is not supported on Windows")
}
