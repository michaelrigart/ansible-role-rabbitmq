ARG BASE
FROM ${BASE}
# Without policy-rc.d, installing a package starts its service, as on a real server.
RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates python3-venv systemd systemd-sysv \
  && rm -rf /var/lib/apt/lists/* /usr/sbin/policy-rc.d
COPY requirements.txt /tmp/requirements.txt
RUN python3 -m venv /opt/ansible \
  && /opt/ansible/bin/pip install --no-cache-dir "$(grep '^ansible==' /tmp/requirements.txt)"
ENV PATH=/opt/ansible/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
CMD ["/sbin/init"]
