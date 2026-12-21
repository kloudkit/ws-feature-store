import subprocess

from python_on_whales import docker

from kloudkit.testshed import HttpProbe

import pytest


@pytest.fixture(scope="session")
def shed_container_defaults():
  return {"probe": HttpProbe("http://localhost/v2/")}


@pytest.fixture(scope="session")
def tls(tmp_path_factory):
  path = tmp_path_factory.mktemp("tls")
  subprocess.run(
    [
      "openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1",
      "-nodes", "-days", "1", "-subj", "/CN=fs.internal",
      "-addext", "subjectAltName=DNS:fs.internal,DNS:registry.internal,IP:127.0.0.1",
      "-addext", "basicConstraints=critical,CA:FALSE",
      "-keyout", path / "tls.key", "-out", path / "tls.crt",
    ],
    check=True,
    capture_output=True,
  )
  path.chmod(0o755)
  (path / "tls.key").chmod(0o644)

  return path


@pytest.fixture(scope="session")
def offline(shed_state):
  network = f"{shed_state.network}-offline"
  subprocess.run(["docker", "network", "create", "--internal", network], check=True, capture_output=True)

  yield network

  docker.network.remove(network)


@pytest.fixture(scope="module")
def store(docker_module_sidecar, offline, tls):
  return docker_module_sidecar(
    "shed",
    networks=[offline],
    network_aliases=["fs.internal"],
    volumes=[(tls, "/etc/zot/tls")],
    probe=HttpProbe("https://localhost/v2/", command="curl -k"),
  )


@pytest.fixture(scope="module")
def client(docker_module_sidecar, store, offline, tls, project_root):
  return docker_module_sidecar(
    "pixi",
    networks=[offline],
    command=["sleep", "infinity"],
    envs={"SSL_CERT_FILE": "/ca.crt"},
    volumes=[(tls / "tls.crt", "/ca.crt"), (project_root.parent / "lock", "/lock")],
  )
