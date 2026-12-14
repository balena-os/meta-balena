SUMMARY = "Audit logging"
DESCRIPTION = "Adds the Linux audit daemon (auditd) with a default ruleset, sending audit events to the host journal. For fleets that need a host-level record of security-relevant activity, for example for compliance."
LICENSE = "MIT"

inherit balena-hostapp-extension

IMAGE_INSTALL:append = " balena-audit"
