# 0001. Stack: Swift 6.4 with Hummingbird 2, React PWA, Docker

- Status: accepted
- Date: 2026-11-29
- Decided by: Ian

## Decision

- Backend: Swift 6.4 (Swift 6 language mode, complete strict concurrency) on Hummingbird 2.
- Server logic lives in framework-free Swift packages (`StarkCore`, `PlexKit`, `SiloKit`) that a
  future native iOS app can import unchanged. Only the HTTP transport differs per platform.
- Frontend: React, TypeScript and Vite, installable as a PWA, served as static files by the backend.
- Hosting: a single Linux Docker container with one `/config` volume.

## Why

Hummingbird 2 is built on async/await and structured concurrency from the start, which suits a
small service with live event streams. React has the deepest library support for live tables,
charts and touch-friendly sheets. Keeping server logic out of the web framework keeps the iOS app
option open.

## Consequences

The toolchain is pinned to the `swift:6.4.x` image. Observation (`@Observable` and the
`Observations` async sequence) is used for shared state; its Linux behaviour is verified as the
server feeds are built.
