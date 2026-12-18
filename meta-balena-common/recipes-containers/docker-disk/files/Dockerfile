FROM docker:29.10.2-dind@sha256:13e787938caa6db4659ffe840640dddf1c406e2cff139d315df75c3407345ca5
RUN apk add --update util-linux shadow e2fsprogs jq curl && rm -rf /var/cache/apk/*
COPY entry.sh balena-api.inc /
RUN chmod a+x /entry.sh

VOLUME /resin-data

CMD /entry.sh
