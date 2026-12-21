# syntax=docker/dockerfile:1.25

# renovate: datasource=docker depName=ghcr.io/kloudkit/base-image
ARG base_tag=v0.1.5
# renovate: datasource=docker depName=ghcr.io/project-zot/zot
ARG zot_tag=v2.1.24

FROM ghcr.io/project-zot/zot:${zot_tag} AS zot

FROM ghcr.io/kloudkit/base-image:${base_tag}

ARG TARGETARCH

COPY --from=zot /usr/local/bin/zot-linux-${TARGETARCH} /usr/local/bin/zot
COPY zot.json /etc/zot/config.json
COPY store /var/lib/registry

EXPOSE 443

ENTRYPOINT ["zot", "serve", "/etc/zot/config.json"]
