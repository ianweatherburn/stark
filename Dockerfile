# syntax=docker/dockerfile:1

# 1. Web app
FROM node:22-bookworm-slim AS web
WORKDIR /web
RUN corepack enable
COPY web/package.json web/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY web/ ./
RUN pnpm build

# 2. Swift server, with the Swift runtime linked in so the final image needs no toolchain
FROM swift:6.4.3-noble AS build
WORKDIR /build
COPY Package.swift Package.resolved ./
RUN swift package resolve
COPY Sources ./Sources
COPY Tests ./Tests
RUN swift build -c release --static-swift-stdlib --product Stark \
 && cp "$(swift build -c release --show-bin-path)/Stark" /build/Stark

# 3. Runtime
FROM ubuntu:24.04
ARG STARK_BUILD_NUMBER=""
ARG STARK_COMMIT=""
ARG STARK_BUILD_DATE=""
# CA certificates and time zones come from the Swift image, which already has them, so the build
# never needs Ubuntu's package servers (they are sometimes unreachable).
COPY --from=build /etc/ssl/certs /etc/ssl/certs
COPY --from=build /usr/share/ca-certificates /usr/share/ca-certificates
COPY --from=build /usr/share/zoneinfo /usr/share/zoneinfo
# Ubuntu images ship a user with UID 1000; rename it rather than add a second one.
RUN usermod --login stark --home /config --groups "" ubuntu \
 && groupmod --new-name stark ubuntu \
 && mkdir -p /config /app \
 && chown stark:stark /config
COPY --from=build /build/Stark /app/Stark
COPY --from=web /web/dist /app/web
COPY VERSION CHANGELOG.md /app/

ENV STARK_HOST=0.0.0.0 \
    STARK_PORT=8080 \
    STARK_CONFIG_DIR=/config \
    STARK_RESOURCES_DIR=/app \
    STARK_BUILD_NUMBER=${STARK_BUILD_NUMBER} \
    STARK_COMMIT=${STARK_COMMIT} \
    STARK_BUILD_DATE=${STARK_BUILD_DATE}

USER stark
VOLUME /config
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 CMD ["/app/Stark", "healthcheck"]
ENTRYPOINT ["/app/Stark"]
