package main

import (
	"context"
	"errors"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"way2offer-web/internal/httpapi"
	"way2offer-web/internal/storage"
)

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func main() {
	port := envOr("WAY2OFFER_PORT", "8080")
	dataDir := envOr("WAY2OFFER_DATA_DIR", "./data")
	obsidianDir := os.Getenv("WAY2OFFER_OBSIDIAN_DIR")
	accessToken := os.Getenv("WAY2OFFER_ACCESS_TOKEN")

	store, err := storage.New(dataDir, obsidianDir)
	if err != nil {
		log.Fatalf("init storage failed: %v", err)
	}
	apiServer, err := httpapi.NewServer(store, accessToken)
	if err != nil {
		log.Fatalf("init http server failed: %v", err)
	}

	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           apiServer.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("Way2Offer Web listening on http://0.0.0.0:%s (data=%s, auth=%v)", port, store.DataDir, accessToken != "")
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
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
