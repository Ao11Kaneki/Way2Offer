package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"runtime"
	"strings"
	"syscall"
	"time"

	"way2offer-web/internal/httpapi"
	"way2offer-web/internal/storage"
)

func envOr(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func envBool(key string) bool {
	v := strings.ToLower(strings.TrimSpace(os.Getenv(key)))
	return v == "1" || v == "true" || v == "yes"
}

func openBrowser(url string) {
	var cmd *exec.Cmd
	switch runtime.GOOS {
	case "darwin":
		cmd = exec.Command("open", url)
	case "windows":
		cmd = exec.Command("rundll32", "url.dll,FileProtocolHandler", url)
	default:
		cmd = exec.Command("xdg-open", url)
	}
	if err := cmd.Start(); err != nil {
		log.Printf("auto-open browser skipped (%v); open manually: %s", err, url)
	}
}

func main() {
	portFlag := flag.String("port", envOr("WAY2OFFER_PORT", "8080"), "HTTP listen port (or WAY2OFFER_PORT)")
	dataFlag := flag.String("data", envOr("WAY2OFFER_DATA_DIR", "./data"), "Data directory path (or WAY2OFFER_DATA_DIR)")
	obsidianFlag := flag.String("obsidian", strings.TrimSpace(os.Getenv("WAY2OFFER_OBSIDIAN_DIR")), "Optional Obsidian vault directory (or WAY2OFFER_OBSIDIAN_DIR)")
	openFlag := flag.Bool("open", envBool("WAY2OFFER_OPEN"), "Open default browser automatically when ready (or WAY2OFFER_OPEN=1)")
	flag.Parse()

	port := strings.TrimSpace(*portFlag)
	dataDir := strings.TrimSpace(*dataFlag)
	obsidianDir := strings.TrimSpace(*obsidianFlag)
	accessToken := strings.TrimSpace(os.Getenv("WAY2OFFER_ACCESS_TOKEN"))

	store, err := storage.New(dataDir, obsidianDir)
	if err != nil {
		log.Fatalf("init storage failed: %v", err)
	}
	apiServer, err := httpapi.NewServer(store, accessToken)
	if err != nil {
		log.Fatalf("init http server failed: %v", err)
	}

	ln, err := net.Listen("tcp", ":"+port)
	if err != nil {
		log.Fatalf("listen :%s failed (%v) — 端口已被占用时可改用 WAY2OFFER_PORT=8081 或先停止旧服务", port, err)
	}

	srv := &http.Server{
		Handler:           apiServer.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	localURL := "http://localhost:" + port
	go func() {
		log.Printf("Way2Offer Web listening on %s (data=%s, auth=%v)", localURL, store.DataDir, accessToken != "")
		if *openFlag {
			go func() {
				time.Sleep(150 * time.Millisecond)
				openBrowser(localURL)
			}()
		}
		if err := srv.Serve(ln); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := srv.Shutdown(ctx); err != nil {
		log.Printf("graceful shutdown error: %v", err)
	}
}
