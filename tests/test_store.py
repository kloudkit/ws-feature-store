import json
import os
import socket
import subprocess

from kloudkit.testshed import InlineVolume, LogProbe

import pytest


ACCEPT = "Accept: application/vnd.oci.image.manifest.v1+json"
CHANNELS = 'channels = ["oci://fs.internal/kloudkit", "oci://fs.internal/conda-forge"]'
SUBDIRS = ("linux-64", "linux-aarch64", "noarch")


def _get(store, path):
  return json.loads(
    store.execute(["curl", "-fsSLk", "-H", ACCEPT, f"https://localhost/v2/{path}"])
  )


def _reference(record):
  name = f"zzz{record['name']}" if record["name"].startswith("_") else record["name"]
  tag = f"{record['version']}-{record['build']}"

  for char, escaped in (("+", "__p__"), ("!", "__e__"), ("=", "__eq__")):
    tag = tag.replace(char, escaped)

  return f"{name}/manifests/{tag}"


@pytest.mark.parametrize("subdir", SUBDIRS)
@pytest.mark.parametrize("channel", ["kloudkit", "conda-forge"])
def test_every_published_record_has_a_manifest(store, channel, subdir):
  repo = f"{channel}/{subdir}"
  digest = _get(store, f"{repo}/repodata.json/manifests/latest")["layers"][0]["digest"]
  repodata = _get(store, f"{repo}/repodata.json/blobs/{digest}")
  records = {**repodata.get("packages", {}), **repodata.get("packages.conda", {})}

  missing = [
    reference
    for reference in map(_reference, records.values())
    if store.http_status(f"https://localhost/v2/{repo}/{reference}", "-k", "-H", ACCEPT) != 200
  ]

  assert not missing


def test_store_alone_locks_every_line_for_both_subdirs(client):
  client.execute(f"mkdir -p /work && sed 's|^channels = .*|{CHANNELS}|' /lock/pixi.toml > /work/pixi.toml")
  client.execute("pixi lock --manifest-path /work/pixi.toml")

  lock = client.fs("/work/pixi.lock")

  assert "oci://fs.internal/" in lock
  assert "linux-aarch64" in lock


def test_every_line_installs_on_linux_64(client):
  client.execute(f"mkdir -p /install && sed 's|^channels = .*|{CHANNELS}|' /lock/pixi.toml > /install/pixi.toml")
  client.execute("pixi install --all --manifest-path /install/pixi.toml")


def test_pixi_global_installs_gh_offline(client):
  client.execute("pixi global install -c oci://fs.internal/kloudkit -c oci://fs.internal/conda-forge gh")

  assert client.execute("gh --version").startswith("gh version")


@pytest.mark.parametrize(
  ("fixture", "url", "status"),
  [
    ("shed", "http://localhost/v2/", 200),
    ("shed", "https://localhost/v2/", 0),
    ("store", "https://localhost/v2/", 200),
    ("store", "http://localhost/v2/", 0),
  ],
)
def test_tls_is_opt_in(request, fixture, url, status):
  assert request.getfixturevalue(fixture).http_status(url, "-k") == status


@pytest.mark.parametrize(("fixture", "url"), [("shed", "http://localhost"), ("store", "https://localhost")])
def test_anonymous_push_is_refused(request, fixture, url):
  container = request.getfixturevalue(fixture)

  assert container.http_status(f"{url}/v2/kloudkit/push/blobs/uploads/", "-k", "-X", "POST") == 401


def test_published_channel_installs_only_with_credentials(docker_sidecar, tls, project_root, tmp_path):
  with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]

  htpasswd = docker_sidecar("httpd", detach=False, entrypoint="htpasswd", command=["-Bbn", "ci", "secret"])
  docker_sidecar(
    "registry",
    publish=[(port, 443)],
    network_aliases=["registry.internal"],
    envs={
      "REGISTRY_HTTP_ADDR": ":443",
      "REGISTRY_HTTP_TLS_CERTIFICATE": "/tls/tls.crt",
      "REGISTRY_HTTP_TLS_KEY": "/tls/tls.key",
      "REGISTRY_AUTH": "htpasswd",
      "REGISTRY_AUTH_HTPASSWD_REALM": "store",
      "REGISTRY_AUTH_HTPASSWD_PATH": "/auth/htpasswd",
    },
    volumes=[(tls, "/tls"), InlineVolume("/auth/htpasswd", htpasswd)],
    probe=LogProbe("listening on"),
  )

  channel = tmp_path / "one" / "conda-forge"
  for subdir in SUBDIRS:
    (channel / subdir).mkdir(parents=True)
  gh = next((project_root.parent / "channels/conda-forge/linux-64").glob("gh-[0-9]*.conda"))
  (channel / "linux-64" / gh.name).write_bytes(gh.read_bytes())

  env = {**os.environ, "SSL_CERT_FILE": str(tls / "tls.crt"), "DOCKER_CONFIG": str(tmp_path)}
  subprocess.run(["rattler-index", "fs", channel], check=True, env=env)
  subprocess.run(["oras", "login", "-u", "ci", "--password-stdin", f"127.0.0.1:{port}"], input=b"secret", check=True, env=env)
  subprocess.run(
    [project_root / "scripts/publish.sh", f"127.0.0.1:{port}/one"],
    check=True,
    env={**env, "CHANNELS": str(tmp_path / "one")},
  )

  auth = {"registry.internal": {"BasicHTTP": {"username": "ci", "password": "secret"}}}
  client = docker_sidecar(
    "pixi",
    command=["sleep", "infinity"],
    envs={"SSL_CERT_FILE": "/ca.crt"},
    volumes=[(tls / "tls.crt", "/ca.crt"), InlineVolume("/auth.json", json.dumps(auth))],
  )
  install = "pixi global install -c oci://registry.internal/one/conda-forge gh"

  assert "authentication" in client.execute(install, check=False).output
  client.execute(f"RATTLER_AUTH_FILE=/auth.json {install}")

  assert client.execute("gh --version").startswith("gh version")
