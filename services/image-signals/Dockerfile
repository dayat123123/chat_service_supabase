FROM golang:1.27.3-alpine3.24@sha256:d200d2dd76b03a99b52651fd1325aff7dcd35422c35c01bac56571b0507f3deb AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/image-signals ./cmd/image-signals

# Debian stable ships Tesseract 5 with the Indonesian and English models (Apache-2.0) and zbarimg (LGPL-2.1).
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      tesseract-ocr tesseract-ocr-ind tesseract-ocr-eng zbar-tools ca-certificates \
 && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/* \
 && groupadd --system --gid 65532 nonroot \
 && useradd --system --uid 65532 --gid 65532 --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin nonroot
COPY --from=build /out/image-signals /image-signals
USER 65532:65532
# Listens on 8080 (ops: /livez, /readyz, /metrics). No EXPOSE on purpose: see docker/pgbouncer/Dockerfile.
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 CMD ["/image-signals", "healthcheck"]
ENTRYPOINT ["/image-signals"]
