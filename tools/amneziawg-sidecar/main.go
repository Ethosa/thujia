// Console AmneziaWG tunnel for Thujia on Windows.
// Reads a wg-quick / AWG .conf (including junk params) and owns a Wintun adapter.
package main

import (
	"fmt"
	"log"
	"os"
	"os/signal"
	"path/filepath"

	"github.com/amnezia-vpn/amneziawg-go/v3/conn"
	"github.com/amnezia-vpn/amneziawg-go/v3/device"
	"github.com/amnezia-vpn/amneziawg-go/v3/tun"
	"github.com/amnezia-vpn/amneziawg-windows/v3/conf"
	"github.com/amnezia-vpn/amneziawg-windows/v3/tunnel/winipcfg"
	"golang.org/x/sys/windows"
)

const version = "amneziawg-go thujia-sidecar v3.1.20260828"

func main() {
	log.SetFlags(0)
	if len(os.Args) >= 2 {
		switch os.Args[1] {
		case "--version", "-version", "version":
			fmt.Println(version)
			return
		}
	}
	confPath, err := configPath(os.Args[1:])
	if err != nil {
		fmt.Fprintf(os.Stderr, "Usage: %s -c <file.conf>\n", filepath.Base(os.Args[0]))
		os.Exit(2)
	}
	if err := run(confPath); err != nil {
		log.Print(err)
		os.Exit(1)
	}
}

func configPath(args []string) (string, error) {
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "-c", "--config", "/tunnelservice":
			if i+1 >= len(args) {
				return "", fmt.Errorf("missing config path")
			}
			return args[i+1], nil
		}
	}
	if len(args) == 1 && !startsWithDash(args[0]) {
		return args[0], nil
	}
	return "", fmt.Errorf("missing config path")
}

func startsWithDash(s string) bool {
	return len(s) > 0 && (s[0] == '-' || s[0] == '/')
}

func run(confPath string) error {
	cfg, err := conf.LoadFromPath(confPath)
	if err != nil {
		return fmt.Errorf("load config: %w", err)
	}
	cfg.DeduplicateNetworkEntries()
	log.Printf("Starting %s (%s)", version, cfg.Name)

	uapiConf, err := cfg.ToUAPI()
	if err != nil {
		return fmt.Errorf("uapi: %w", err)
	}

	wintun, err := tun.CreateTUN(cfg.Name, 0)
	if err != nil {
		return fmt.Errorf("create TUN: %w", err)
	}
	nativeTun, ok := wintun.(*tun.NativeTun)
	if !ok {
		wintun.Close()
		return fmt.Errorf("unexpected TUN type")
	}
	defer nativeTun.Close()

	logger := device.NewLogger(device.LogLevelVerbose, fmt.Sprintf("(%s) ", cfg.Name))
	bind := conn.NewDefaultBind()
	dev := device.NewDevice(wintun, bind, logger)
	defer dev.Close()

	if err := dev.IpcSet(uapiConf); err != nil {
		return fmt.Errorf("set config: %w", err)
	}
	if err := dev.Up(); err != nil {
		return fmt.Errorf("bring up: %w", err)
	}

	if err := configureInterface(windows.AF_INET, cfg, nativeTun); err != nil {
		log.Printf("IPv4 interface config: %v", err)
	}
	if err := configureInterface(windows.AF_INET6, cfg, nativeTun); err != nil {
		log.Printf("IPv6 interface config: %v", err)
	}

	binder, ok := bind.(conn.BindSocketToInterface)
	if ok {
		ourLUID := winipcfg.LUID(nativeTun.LUID())
		var last4, last6 winipcfg.LUID
		var idx4, idx6 uint32
		if err := bindSocketRoute(windows.AF_INET, binder, ourLUID, &last4, &idx4, true); err != nil {
			log.Printf("bind v4 socket: %v", err)
		}
		if err := bindSocketRoute(windows.AF_INET6, binder, ourLUID, &last6, &idx6, true); err != nil {
			log.Printf("bind v6 socket: %v", err)
		}
	}

	log.Println("Tunnel up")
	term := make(chan os.Signal, 1)
	signal.Notify(term, os.Interrupt)
	signal.Notify(term, windows.SIGTERM)
	select {
	case <-term:
	case <-dev.Wait():
	}
	log.Println("Shutting down")
	return nil
}
