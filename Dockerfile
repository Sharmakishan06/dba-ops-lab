FROM postgres:16.8-bookworm AS original
FROM postgres:16-bookworm AS patch
FROM postgres:17-bookworm
COPY tools.sh /opt/tools.sh
RUN bash /opt/tools.sh
# A plain copy uses unprivileged ICMP sockets with --cap-drop ALL.
RUN install -m 0755 /usr/bin/ping /usr/local/bin/ping
COPY --from=original /usr/lib/postgresql/16 /media/base/usr/lib/postgresql/16
COPY --from=original /usr/share/postgresql /media/base/usr/share/postgresql
COPY --from=patch /usr/lib/postgresql/16 /media/patch/usr/lib/postgresql/16
COPY --from=patch /usr/share/postgresql /media/patch/usr/share/postgresql
COPY lab.sh /opt/lab.sh
COPY --chmod=0755 check-tools.sh /usr/local/bin/dba-check
COPY --chmod=0755 dba-tools /usr/local/bin/dba-tools
USER postgres
WORKDIR /tmp
ENTRYPOINT ["/bin/bash","/opt/lab.sh"]
