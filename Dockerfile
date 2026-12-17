# syntax=docker/dockerfile:1

# The image is built, not installed: the binary is the same one a release
# ships, and the demo runs against a config that lives inside the image.
FROM debian:bookworm-slim AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends sbcl make ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN make install PREFIX=/opt/shtar

FROM debian:bookworm-slim
# cmp is diffutils, and every backend is a shell command: these are what the
# image's own demo needs, and nothing else.
RUN apt-get update \
 && apt-get install -y --no-install-recommends coreutils diffutils \
 && rm -rf /var/lib/apt/lists/*

COPY --from=build /opt/shtar /opt/shtar
COPY --from=build /src/demo /opt/shtar/demo
COPY demo/run.sh /usr/local/bin/demo
COPY docker/entry.sh /usr/local/bin/entry
RUN chmod 755 /usr/local/bin/demo /usr/local/bin/entry

ENV PATH=/opt/shtar/bin:$PATH HOME=/root
WORKDIR /root

ENTRYPOINT ["/usr/local/bin/entry"]
CMD ["demo"]
