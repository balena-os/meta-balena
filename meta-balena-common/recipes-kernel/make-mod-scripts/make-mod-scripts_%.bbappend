BBCLASSEXTEND:append = " ${@' '.join('extension-scripts:' + n for n in (d.getVar('KERNEL_EXTENSION_NAMES') or '').split())}"
