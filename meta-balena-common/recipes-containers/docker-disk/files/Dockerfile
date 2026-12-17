# renovate: datasource=docker depName=docker-disk-dind
FROM docker:19.03.10-dind@sha256:764b33780a4306808b7b29b1efde759c6d581fbb5d303660716fcb4eb6a490cd
RUN apk add --update util-linux shadow e2fsprogs jq curl && rm -rf /var/cache/apk/*
COPY entry.sh balena-api.inc /
RUN chmod a+x /entry.sh

VOLUME /resin-data

CMD /entry.sh
