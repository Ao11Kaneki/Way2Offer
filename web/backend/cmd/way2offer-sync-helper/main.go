package main

import (
	"fmt"
	"os"

	"way2offer-web/internal/syncipc"
)

func main() {
	if err := syncipc.ServeStdio(os.Stdin, os.Stdout); err != nil {
		fmt.Fprintf(os.Stderr, "way2offer-sync-helper: %v\n", err)
		os.Exit(1)
	}
}
