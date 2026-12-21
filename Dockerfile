FROM postgres:16.8-bookworm AS original
FROM postgres:16-bookworm AS patch
FROM postgres:17-bookworm
COPY --from=original /usr/lib/postgresql/16 /media/base/usr/lib/postgresql/16
COPY --from=original /usr/share/postgresql /media/base/usr/share/postgresql
COPY --from=patch /usr/lib/postgresql/16 /media/patch/usr/lib/postgresql/16
COPY --from=patch /usr/share/postgresql /media/patch/usr/share/postgresql
COPY lab.sh /opt/lab.sh
USER postgres
WORKDIR /tmp
ENTRYPOINT ["/bin/bash","/opt/lab.sh"]
