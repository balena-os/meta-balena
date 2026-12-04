# kernel-rt.bbclass
#
# Sets the PREEMPT_RT preemption model on a kernel.

inherit kernel-balena-override

# The balena- prefix avoids a clash with device files.
FILESEXTRAPATHS:append := ":${BALENA_COREBASE}/recipes-kernel/linux/files"

# :append for the reason kernel-ebpf.bbclass gives.
KERNEL_BALENA_OVERRIDE_FRAGMENTS:append = " balena-rt.cfg"
