SUMMARY = "Audit logging"
DESCRIPTION = "Adds the Linux audit daemon (auditd) with a default ruleset, sending audit events to the host journal. For fleets that need a host-level record of security-relevant activity, for example for compliance."
LICENSE = "MIT"

inherit balena-hostapp-extension

IMAGE_INSTALL:append = " balena-audit"

# The payload lives under /usr, so the class's default strip of etc, run and
# var stays as is. That also drops the audit package's own /etc configuration
# and the /etc links that would enable its stock units.

# The units and plugin configuration name these binaries by path. Fail the
# build rather than ship a block that cannot start.
BALENA_AUDIT_BINARIES = " \
    ${base_sbindir}/auditd \
    ${base_sbindir}/auditctl \
    ${base_sbindir}/audisp-syslog \
    "

balena_audit_check_rootfs() {
    for f in ${BALENA_AUDIT_BINARIES}; do
        [ -x "${IMAGE_ROOTFS}$f" ] || bbfatal "$f missing from the OS block rootfs"
    done
}
IMAGE_PREPROCESS_COMMAND += "balena_audit_check_rootfs;"
