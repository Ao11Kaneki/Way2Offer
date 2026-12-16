# syntax=docker/dockerfile:1

FROM node:24-alpine AS frontend
WORKDIR /app/frontend
COPY frontend/package*.json ./
RUN npm ci
COPY frontend/ ./
RUN npm run build

FROM golang:1.24-alpine AS backend
WORKDIR /app/backend
COPY backend/go.mod backend/go.sum ./
RUN go mod download
COPY backend/ ./
RUN rm -rf internal/httpapi/dist && mkdir -p internal/httpapi/dist
COPY --from=frontend /app/frontend/dist/ ./internal/httpapi/dist/
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/way2offer-web ./cmd/way2offer-web

FROM alpine:3.21
RUN apk add --no-cache ca-certificates tzdata python3 \
    && adduser -D -u 10001 way2offer \
    && mkdir -p /data \
    && chown -R way2offer:way2offer /data
COPY --from=backend /out/way2offer-web /usr/local/bin/way2offer-web
USER way2offer
ENV WAY2OFFER_PORT=8080 \
    WAY2OFFER_DATA_DIR=/data
VOLUME ["/data"]
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -qO- http://127.0.0.1:8080/api/health >/dev/null || exit 1
ENTRYPOINT ["/usr/local/bin/way2offer-web"]
