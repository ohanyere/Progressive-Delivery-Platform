# syntax=docker/dockerfile:1

FROM golang:1.25.0-alpine3.22 AS build

WORKDIR /src

COPY go.mod go.sum ./
RUN go mod download

COPY cmd ./cmd
COPY internal ./internal

ARG TARGETOS=linux
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
    go build -trimpath -ldflags="-s -w" -o /out/demo-api ./cmd/server

FROM gcr.io/distroless/static-debian12:nonroot

ARG IMAGE_REVISION=unknown
LABEL org.opencontainers.image.title="Progressive Delivery Demo API" \
      org.opencontainers.image.description="Containerized reference workload for progressive delivery demonstrations" \
      org.opencontainers.image.revision="${IMAGE_REVISION}"

COPY --from=build --chown=nonroot:nonroot /out/demo-api /demo-api

USER nonroot:nonroot
EXPOSE 8080
ENTRYPOINT ["/demo-api"]
