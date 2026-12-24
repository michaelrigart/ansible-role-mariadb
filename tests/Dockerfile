ARG IMAGE=debian:13
FROM ${IMAGE}
RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    python3 python3-apt systemd systemd-sysv \
  && rm -f /usr/sbin/policy-rc.d
CMD ["/sbin/init"]
