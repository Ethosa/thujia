//go:build android

package main

import (
	"context"
	"net"
	"time"
)

func init() {
	// CGO is off, so Go reads Android's resolv.conf (nameserver [::1]).
	// The VPN process is bound to the upstream network, and [::1]:53 is
	// then connection refused. Dial public resolvers on that network.
	net.DefaultResolver = &net.Resolver{
		PreferGo: true,
		Dial: func(ctx context.Context, network, _ string) (net.Conn, error) {
			proto := "udp"
			switch network {
			case "tcp", "tcp4", "tcp6":
				proto = "tcp"
			}
			d := net.Dialer{Timeout: 5 * time.Second}
			var last error
			for _, host := range []string{"8.8.8.8", "1.1.1.1"} {
				c, err := d.DialContext(ctx, proto, net.JoinHostPort(host, "53"))
				if err == nil {
					return c, nil
				}
				last = err
			}
			return nil, last
		},
	}
}
