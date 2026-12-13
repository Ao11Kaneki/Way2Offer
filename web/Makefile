.PHONY: test build dev-backend dev-frontend docker-build docker-up

test:
	cd backend && go test -v ./...
	cd frontend && npm run typecheck

build:
	cd frontend && npm run build
	rm -rf backend/internal/httpapi/dist/*
	cp -R frontend/dist/* backend/internal/httpapi/dist/
	cd backend && go build -trimpath -ldflags="-s -w" -o bin/way2offer-web ./cmd/way2offer-web

dev-backend:
	cd backend && WAY2OFFER_DATA_DIR=../data go run ./cmd/way2offer-web

dev-frontend:
	cd frontend && npm run dev

docker-build:
	docker build -t way2offer-web:local .

docker-up:
	docker compose up -d --build
