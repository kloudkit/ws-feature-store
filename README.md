![Kloud Workspace — configured development by KloudKIT](https://raw.githubusercontent.com/kloudkit/ws-meta/main/shared/brand/banner-strip-wordmark-blue.png)

# Kloud Workspace • Feature Store

> 📦 Offline conda channels for **Kloud Workspace**, served from an OCI registry

[![Stars](https://img.shields.io/github/stars/kloudkit?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNTYgMjU2Ij4KPHBhdGggZD0iTTIzNS4yNCw4NC4zOGwtMjguMDYsMjMuNjgsOC41NiwzNS4zOWExMy4zNCwxMy4zNCwwLDAsMS01LjA5LDEzLjkxLDEzLjU0LDEzLjU0LDAsMCwxLTE1LC42OUwxNjQsMTM5bC0zMS42NSwxOS4wNmExMy41MSwxMy41MSwwLDAsMS0xNS0uNjksMTMuMzIsMTMuMzIsMCwwLDEtNS4xLTEzLjkxbDguNTYtMzUuMzlMOTIuNzYsODQuMzhhMTMuMzksMTMuMzksMCwwLDEsNy42Ni0yMy41OGwzNi45NC0yLjkyLDE0LjIxLTMzLjY2YTEzLjUxLDEzLjUxLDAsMCwxLDI0Ljg2LDBsMTQuMjEsMzMuNjYsMzYuOTQsMi45MmExMy4zOSwxMy4zOSwwLDAsMSw3LjY2LDIzLjU4Wk04OC4xMSwxMTEuODlhOCw4LDAsMCwwLTExLjMyLDBMMTguMzQsMTcwLjM0YTgsOCwwLDAsMCwxMS4zMiwxMS4zMmw1OC40NS01OC40NUE4LDgsMCwwLDAsODguMTEsMTExLjg5Wm0tLjUsNjEuMTlMMzQuMzQsMjI2LjM0YTgsOCwwLDAsMCwxMS4zMiwxMS4zMmw1My4yNi01My4yN2E4LDgsMCwwLDAtMTEuMzEtMTEuMzFabTczLTEtNTQuMjksNTQuMjhhOCw4LDAsMCwwLDExLjMyLDExLjMybDU0LjI4LTU0LjI4YTgsOCwwLDAsMC0xMS4zMS0xMS4zMloiIHN0eWxlPSJmaWxsOiAjQ0FEM0Y1OyIvPgo8L3N2Zz4%3D&logoColor=c6d0f5&labelColor=414559&color=yellow)](https://github.com/kloudkit/ws-meta/stargazers)
[![Docker](https://img.shields.io/badge/v0.4.0-dockertag?style=for-the-badge&logo=docker&logoColor=c6d0f5&label=docker&labelColor=414559&color=ef9f76)](https://github.com/orgs/kloudkit/packages/container/package/workspace)
[![Documentation](https://img.shields.io/badge/Browse-a?style=for-the-badge&logo=readthedocs&logoColor=c6d0f5&label=Documentation&labelColor=414559&color=85c1dc)](https://ws.kloudkit.com)
[![License](https://img.shields.io/github/license/kloudkit/ws-feature-store?style=for-the-badge&logo=opensourceinitiative&logoColor=c6d0f5&labelColor=414559&color=8caaee)](https://github.com/kloudkit/ws-feature-store/blob/main/LICENSE)

---

```sh
# TL-DR; ⚡ Power your batteries now!
docker run -p 8080:8080 ghcr.io/kloudkit/workspace:latest
```

## Run the store

The image is [zot](https://zotregistry.dev) serving two conda channels, `kloudkit` and
`conda-forge`, over HTTPS on port 443.
Anonymous clients can read; nobody can push.
Mount a certificate the workspaces trust at `/etc/zot/tls/tls.crt` and `tls.key`;
without one zot exits.

```sh
docker run -d -p 443:443 -v ./tls:/etc/zot/tls:ro ghcr.io/kloudkit/ws-feature-store:v2026.12
```

The channels are `oci://<host>/kloudkit` and `oci://<host>/conda-forge`, in that order.
Images are tagged by build date (`vYYYY.MM` or `vYYYY.MM.DD`).

## What is in it

[`src/store.yaml`](src/store.yaml) is the only place a store version is pinned:

- `conda-forge`: each package with the version lines it keeps (`dotnet: ["10.0", "11.0"]`);
  `[]` keeps the newest only.
  The store holds the newest build of each line and its whole dependency closure.
- `kloudkit`: packages built here.
  Repacks of upstream releases (`url` with `{version}` and `{arch}`, a `sha256` per subdir,
  `bin` or a Helm `plugin`), and `php-gd` and `php-pcov`, compiled against each kept `php` line.

`src/scripts/update.sh` (monthly in CI) moves every `kloudkit` entry to its newest upstream release
and rewrites its checksums.

## Build a store

With [pixi](https://pixi.sh) on Linux:

```sh
pixi run build                 # src/recipes/ -> output/<subdir>/ for this machine
SUBDIR=linux-aarch64 pixi run build   # cross-built, tests skipped
pixi run collect               # lock/pixi.lock and channels/{kloudkit,conda-forge}/
pixi run publish --oci-layout store
docker build -t ws-feature-store .
```

`build` builds for the machine it runs on; CI builds `linux-aarch64` natively on an arm runner.
`collect` fails, naming the package, when a `kloudkit` entry is missing from `output/<subdir>`.
A shorter `store.yaml` (`STORE=my-store.yaml`) builds a partial store with the same steps.

`src/scripts/check.sh <host> [<ca.crt>]` checks a running store after `collect`: it fetches the
manifest of every package in every published `repodata.json`, locks every line for
`linux-64` and `linux-aarch64` against the store alone, installs every line on `linux-64`
and installs `gh` with `pixi global`.

## Publish to another registry

The same channels can live in any registry, such as Harbor or JFrog, that:

- serves the OCI distribution API over HTTPS with a certificate the workspaces trust;
- accepts nested repository names and OCI 1.1 artifacts with conda's media types
  (`application/vnd.conda.package.v2`, `application/vnd.conda.repodata.v1+json`);
- answers with a Bearer challenge whose realm is an absolute `https://` URL, or accepts the
  credentials directly (JFrog needs its external base URL set).

The channels a workspace lists must together hold every dependency of every package in them.

```sh
oras login registry.example.com
pixi run publish registry.example.com/team/store
```

Every subdir is pushed package by package, then its `repodata.json:latest`, and every channel
publishes `noarch/repodata.json:latest`, even when it is empty:

- `<channel>/<subdir>/repodata.json:latest`
- `<channel>/<subdir>/<package>:<version>-<build>`, with `+`, `!` and `=` written as
  `__p__`, `__e__` and `__eq__`, and a leading `_` in a package name as `zzz_`

Publishing never deletes a tag.
Clients with credentials read them from `RATTLER_AUTH_FILE`.

## Documentation

The full guide *(including advanced usage and API reference)* is available at
<https://ws.kloudkit.com>.

### Offline Documentation

Want to browse the docs locally?
If you have Docker installed, run:

```sh
docker run -p 8088:80 ghcr.io/kloudkit/ws-docs
```

Then open `http://localhost:8088` in your browser.

## Issues & Project Management

All bug reports, feature requests, discussions, and project planning live in the
central [`kloudkit/ws-meta`](https://github.com/kloudkit/ws-meta) repository.

Please search or open issues there instead of in individual project repos.

## License

Released under the [**MIT License**](https://github.com/kloudkit/ws-feature-store/blob/main/LICENSE)
