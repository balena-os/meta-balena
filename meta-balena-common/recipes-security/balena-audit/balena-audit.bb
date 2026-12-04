SUMMARY = "Linux Audit configuration for the balena audit OS block"
DESCRIPTION = "Runs auditd with a locked ruleset and sends audit records to \
the host journal. All configuration and units live under /usr, so nothing \
depends on the /etc configuration or units of the audit recipe, which differ \
between audit releases."
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${BALENA_COREBASE}/COPYING.Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"

SRC_URI = " \
    file://auditd.conf \
    file://syslog.conf \
    file://audit.rules \
    file://balena-auditd.service \
    file://balena-audit-rules.service \
    "

inherit allarch

# auditd is started with -c pointing here
BALENA_AUDIT_CONFDIR = "${datadir}/balena-audit"

BALENA_AUDIT_UNITS = "balena-auditd.service balena-audit-rules.service"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
    install -d -m 0750 ${D}${BALENA_AUDIT_CONFDIR}/plugins.d
    # auditd and auditctl refuse configuration that is not owned by root or
    # is writable by others
    install -m 0640 ${UNPACKDIR}/auditd.conf ${D}${BALENA_AUDIT_CONFDIR}/
    install -m 0640 ${UNPACKDIR}/audit.rules ${D}${BALENA_AUDIT_CONFDIR}/
    install -m 0640 ${UNPACKDIR}/syslog.conf ${D}${BALENA_AUDIT_CONFDIR}/plugins.d/

    # Enabled with static .wants links rather than inherit systemd: the class
    # enables units with links under /etc, which balena-hostapp-extension
    # strips from the OS block rootfs.
    install -d ${D}${systemd_system_unitdir}/multi-user.target.wants
    for unit in ${BALENA_AUDIT_UNITS}; do
        install -m 0644 ${UNPACKDIR}/$unit ${D}${systemd_system_unitdir}/
        ln -s ../$unit ${D}${systemd_system_unitdir}/multi-user.target.wants/$unit
    done

    sed -i \
        -e 's,@SBINDIR@,${base_sbindir},g' \
        -e 's,@BALENA_AUDIT_CONFDIR@,${BALENA_AUDIT_CONFDIR},g' \
        ${D}${BALENA_AUDIT_CONFDIR}/auditd.conf \
        ${D}${BALENA_AUDIT_CONFDIR}/plugins.d/syslog.conf \
        ${D}${systemd_system_unitdir}/balena-auditd.service \
        ${D}${systemd_system_unitdir}/balena-audit-rules.service
}

FILES:${PN} = " \
    ${BALENA_AUDIT_CONFDIR} \
    ${systemd_system_unitdir} \
    "

# auditd, auditctl and audisp-syslog
RDEPENDS:${PN} = "auditd audispd-plugins"
