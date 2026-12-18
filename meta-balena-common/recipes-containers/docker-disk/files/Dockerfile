FROM docker:26.1.4-dind@sha256:dd43b430341a40d88f4f30edb03865daa9d6fa39c9b1da70f27e2a89cec3eae1
RUN apk add --update util-linux shadow e2fsprogs jq curl && rm -rf /var/cache/apk/*
COPY entry.sh balena-api.inc /
RUN chmod a+x /entry.sh

VOLUME /resin-data

CMD /entry.sh
