#!/bin/sh
# Applies the role to a primary and a replica in systemd containers and checks the result.
# Usage: tests/run.sh <image>, for example tests/run.sh debian:13
set -eu

if [ $# -ne 1 ]; then
  echo 'usage: tests/run.sh <image>' >&2
  exit 1
fi

image=$1
cd "$(dirname "$0")/.."

ansible-galaxy collection install --offline -r requirements.yml
ansible-lint --strict --offline --config-file /dev/null
ansible-lint --strict --config-file /dev/null

tag="mariadb-role-$(printf %s "$image" | tr ':/' '--')"
prefix="$tag-$$"
export MARIADB_TEST_PREFIX="$prefix"
log=$(mktemp)

cleanup() {
  docker rm -f "$prefix-primary" "$prefix-replica" >/dev/null 2>&1 || true
  docker network rm "$prefix" >/dev/null 2>&1 || true
  rm -f "$log"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

play() {
  ansible-playbook -i tests/inventory "$@"
}

play_unchanged() {
  play tests/test.yml >"$log" || { cat "$log"; exit 1; }
  cat "$log"
  if [ "$(grep -c 'changed=0 .*failed=0' "$log")" -ne 2 ]; then
    echo "The run changed something, or did not reach both hosts" >&2
    exit 1
  fi
}

docker build --build-arg "IMAGE=$image" -t "$tag" tests
docker network create "$prefix" >/dev/null
for host in primary replica; do
  docker run -d --name "$prefix-$host" --hostname "mariadb-$host" \
    --network "$prefix" --network-alias "mariadb-$host" \
    --privileged --cgroupns=private --tmpfs /run --tmpfs /tmp "$tag" >/dev/null
done
for host in primary replica; do
  tries=60
  until docker exec "$prefix-$host" systemctl is-system-running 2>/dev/null |
    grep -qE 'running|degraded'; do
    tries=$((tries - 1))
    [ "$tries" -gt 0 ] || { echo "systemd did not start on $host" >&2; exit 1; }
    sleep 1
  done
done

echo "== First run"
play tests/test.yml

echo "== Second run, must change nothing"
play_unchanged

echo "== Result on a fresh host"
play tests/verify.yml

echo "== Upgrade of what an old installation can hold"
play tests/seed.yml
play tests/test.yml

echo "== Second run after the upgrade, must change nothing"
play_unchanged

echo "== Result after the upgrade"
play tests/verify.yml
