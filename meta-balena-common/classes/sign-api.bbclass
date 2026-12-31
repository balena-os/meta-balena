#
# Access to the balena signing service.
#
# The API key travels in the process environment, from the bitbake caller down
# to curl. It never enters the datastore, so no task script, task log or task
# signature holds its value.
#
# The signing classes here declare the prefunc for their own tasks. A task in
# another layer that calls do_sign_rsa must declare it as well:
#
#     do_sign_something[prefuncs] += "sign_api_env"
#

# bitbake-worker clears os.environ in each task process, so only a prefunc can
# put the key back. BB_ORIGENV holds the unfiltered caller environment.
python sign_api_env() {
    if not d.getVar('SIGN_API'):
        return

    origenv = d.getVar('BB_ORIGENV', False)
    key = origenv.getVar('SIGN_API_KEY') if origenv else None
    if not key:
        bb.fatal("SIGN_API_KEY is not set in the build environment")

    os.environ['SIGN_API_KEY'] = key
}

# BB_ORIGENV is in BB_HASHCONFIG_IGNORE_VARS but not in BB_BASEHASH_IGNORE_VARS.
# Its value is a datastore object. The basehash uses str() of each dependency,
# which gives a different address on each parse.
sign_api_env[vardepsexclude] = "BB_ORIGENV"

# usage: sign_api_request <path> <response file> [curl options]
#
# Authentication and transport. The caller states the method and the body.
sign_api_request() {
    _sign_api_path="$1"
    _sign_api_res="$2"
    shift 2

    if [ -z "${SIGN_API}" ]; then
        bbfatal "Signing API not defined"
    fi

    (
        # The shell traces builtins, and the trace would print the key.
        # Every reference to the key stays below this line.
        set +x
        # Reached when the calling task misses the sign_api_env prefunc.
        # bbfatal exits the subshell, and set -e then fails the task.
        if [ -z "$SIGN_API_KEY" ]; then
            bbfatal "SIGN_API_KEY is not in the task environment"
        fi
        # No braces: bitbake expands ${...} only, so the script holds the name.
        # curl reads the header from stdin and printf is a builtin, so no
        # argument list holds the value.
        # A quoted curl config value treats \ and " as special.
        _sign_api_key=$(printf '%s' "$SIGN_API_KEY" | sed 's/[\\"]/\\&/g')
        printf 'header = "X-API-Key: %s"\n' "$_sign_api_key" \
            | CURL_CA_BUNDLE="${STAGING_DIR_NATIVE}/etc/ssl/certs/ca-certificates.crt" \
              curl --config - \
                   --fail \
                   --retry 5 \
                   --silent \
                   --show-error \
                   --output "$_sign_api_res" \
                   "$@" \
                   "${SIGN_API}$_sign_api_path"
    )
}

# usage: sign_api_post_json <path> <request file> <response file> [curl options]
#
# The request shape the signing endpoints share. A GET caller uses
# sign_api_request directly.
sign_api_post_json() {
    _sign_api_json_path="$1"
    _sign_api_json_req="$2"
    _sign_api_json_res="$3"
    shift 3

    sign_api_request "$_sign_api_json_path" "$_sign_api_json_res" \
        -X POST \
        -H "Content-Type: application/json" \
        -d "@$_sign_api_json_req" \
        "$@"
}
