#
# Balena RPI signing support
#

inherit sign-api

# The task that calls this must declare: [prefuncs] += "sign_api_env"
do_sign_rsa() {
    SIGNING_ARTIFACT="${1}"
    SIGNED_ARTIFACT="${2:-"${1}.sig"}"

    if [ -z "${SIGNING_ARTIFACT}" ]; then
        bbfatal "Nothing to sign"
    fi

    if [ "x${SIGN_API}" = "x" ]; then
        bbnote "Signing API not defined"
        return 1
    fi

    if [ "x${SIGN_RSA_KEY_ID}" = "x" ]; then
        bbfatal "RSA key ID must be defined"
    fi

    REQUEST_FILE=$(mktemp)
    RESPONSE_FILE=$(mktemp)
    _size=$(du -b "${SIGNING_ARTIFACT}" | awk '{print $1}')
    # Timeout is 1 minute plus 1 minute per MB
    _timeout=$(expr 60 +  $_size / 1024 / 1024 \* 60)
    echo "{\"key_id\": \"${SIGN_RSA_KEY_ID}\", \"payload\": \"$(base64 -w 0 ${SIGNING_ARTIFACT})\"}" > "${REQUEST_FILE}"
    if sign_api_post_json "/rsa/sign" "${REQUEST_FILE}" "${RESPONSE_FILE}" --max-time ${_timeout}; then
        jq -r ".signature" < "${RESPONSE_FILE}" | base64 -d > "${SIGNED_ARTIFACT}"
    else
        bbfatal "Failed to sign ${SIGNING_ARTIFACT} with error $?"
    fi
    rm -f "${REQUEST_FILE}" "${RESPONSE_FILE}"
}

DEPENDS:append = " curl-native jq-native coreutils-native ca-certificates-native"
