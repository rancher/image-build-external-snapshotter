ARG GO_IMAGE=rancher/hardened-build-base:v1.26.12b2

# Image that provides cross compilation tooling.
FROM --platform=$BUILDPLATFORM rancher/mirrored-tonistiigi-xx:1.6.1 AS xx

FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS base-builder
# copy xx scripts to your build stage
COPY --from=xx / /
RUN apk add file make git patch
ARG TARGETPLATFORM

# Build the two snapshot binaries
FROM base-builder AS builder
ARG PKG=github.com/kubernetes-csi/external-snapshotter
ARG TAG
RUN git clone --depth=1 https://${PKG}.git $GOPATH/src/${PKG}
WORKDIR $GOPATH/src/${PKG}
RUN git fetch --all --tags --prune
RUN git checkout tags/${TAG} -b ${TAG}
COPY go-mod-overrides ./go-mod-overrides
RUN go-mod-replacer -local ./go-mod-overrides
# cross-compilation setup
ARG TARGETARCH
ENV GO_LDFLAGS="-s -X ${PKG}/version.Version=${TAG}"
RUN xx-go --wrap && \
    GOFIPS140=v1.26.0 go-build-static.sh -gcflags=-trimpath=${GOPATH}/src -o "/csi-snapshotter" ./cmd/csi-snapshotter && \
    GOFIPS140=v1.26.0 go-build-static.sh -gcflags=-trimpath=${GOPATH}/src -o "/snapshot-controller" ./cmd/snapshot-controller

RUN xx-verify --static /csi-snapshotter /snapshot-controller
RUN go-assert-fips.sh /csi-snapshotter /snapshot-controller

# Labels copied from upstream images
FROM scratch AS snapshot-controller
LABEL description="Snapshot Controller"
COPY --from=builder /snapshot-controller /snapshot-controller
ENTRYPOINT ["/snapshot-controller"]

FROM scratch AS csi-snapshotter
LABEL description="CSI External Snapshotter Sidecar"
COPY --from=builder /csi-snapshotter /csi-snapshotter
ENTRYPOINT ["/csi-snapshotter"]
