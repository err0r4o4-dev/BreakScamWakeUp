# syntax=docker/dockerfile:1
FROM golang:1.27.5-bookworm AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY cmd/ cmd/
COPY internal/ internal/
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 go build -trimpath -o /out/api ./cmd/api && \
    CGO_ENABLED=0 go build -trimpath -o /out/migrate ./cmd/migrate && \
    CGO_ENABLED=0 go build -trimpath -o /out/devcall ./cmd/devcall && \
    CGO_ENABLED=0 go build -trimpath -o /out/devtoken ./cmd/devtoken

FROM alpine:3.23 AS runtime
RUN addgroup -S -g 10001 app && adduser -S -D -H -u 10001 -G app app
COPY --from=build /out/api /out/migrate /out/devcall /out/devtoken /usr/local/bin/
USER app
EXPOSE 8080
CMD ["/usr/local/bin/api"]
