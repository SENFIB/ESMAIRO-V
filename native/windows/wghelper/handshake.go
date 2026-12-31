package main

import (
	"strconv"
	"strings"
)

// hasConfirmedHandshake reports whether wireguard-go has observed a real
// handshake. A started device or an open TUN interface is not sufficient for
// the public Connected state.
func hasConfirmedHandshake(configuration string) bool {
	for _, line := range strings.Split(configuration, "\n") {
		if value, ok := strings.CutPrefix(line, "last_handshake_time_sec="); ok {
			if parsed, err := strconv.ParseInt(value, 10, 64); err == nil && parsed > 0 {
				return true
			}
		}
	}
	return false
}
