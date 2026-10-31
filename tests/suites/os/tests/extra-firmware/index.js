/* Copyright 2019 balena
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

'use strict';

const path = require('path');

const VOLUME_NAME = 'extra-firmware';
const FIRMWARE_FILENAME = 'test_extra_firmware.bin';
const FIRMWARE_CONTAINER_NAME = 'extra-linux-firmware';
const SYSFS_PATH = '/sys/module/firmware_class/parameters/path';
const TRIGGER_PATH = '/sys/devices/virtual/misc/test_firmware/trigger_request';
const CONFIG_PATH = '/mnt/boot/config.json';
const CONFIG_BACKUP_PATH = '/mnt/state/config.json.extra-firmware-test-backup';

// ============================================================================
// Helper functions
// ============================================================================

const backupConfig = async (worker, link, test) => {
    test.comment('Backing up config.json...');
    await worker.executeCommandInHostOS(
        `cp ${CONFIG_PATH} ${CONFIG_BACKUP_PATH}`,
        link,
    );
};

const restoreConfig = async (worker, link, test) => {
    test.comment('Restoring config.json...');
    await worker.executeCommandInHostOS(
        `test -f ${CONFIG_BACKUP_PATH} && mv ${CONFIG_BACKUP_PATH} ${CONFIG_PATH} || true`,
        link,
    );
};

/**
 * Ask the test_firmware module to load FIRMWARE_FILENAME.
 * if the firmware is found, the content is of the fw is written to /dev/test_firmware
 * otherwise, /dev/test_firmware is empty
 * Returns the modprobe exit code and the content.
 */
const requestFirmware = async (worker, link) => {
    // Without the module the request also reads empty
    const code = await worker.executeCommandInHostOS('modprobe test_firmware ; echo $?', link);
    const content = await worker.executeCommandInHostOS(
        `sh -c 'echo -n ${FIRMWARE_FILENAME} > ${TRIGGER_PATH}; cat /dev/test_firmware'`,
        link,
    );
    return { code: code.trim(), content: content.trim() };
};

/**
 * Check if config.json has extraFirmwareVol set
 */
const getConfigExtraFirmwareVol = async (worker, link) => {
    const value = await worker.executeCommandInHostOS(
        `jq -r '.os.kernel.extraFirmwareVol // empty' ${CONFIG_PATH}`,
        link,
    );
    return value.trim();
};

/**
 * Check the current sysfs firmware path
 */
const getSysfsFirmwareClassValue = async (worker, link) => {
    const value = await worker.executeCommandInHostOS(
        `cat ${SYSFS_PATH} 2>/dev/null || echo ""`,
        link,
    );
    return value.trim();
};

/**
 * Get firmware directory from Docker volume mountpoint
 */
const getFirmwareDir = async (worker, link) => {
    const mountpoint = await worker.executeCommandInHostOS(
        `balena volume inspect ${VOLUME_NAME} | jq -r ".[].Mountpoint"`,
        link,
    );
    return mountpoint.trim();
};

/**
 * Check if secureboot is enabled based on FLASHER_SECUREBOOT environment variable
 */
const isSecureBootEnabled = () => {
    return ['1', 'true'].includes(process.env.FLASHER_SECUREBOOT);
};

// ============================================================================
// Test step functions
// ============================================================================

const verifyFirmware = async (worker, link, test) => {
    test.comment('Verifying firmware file...');
    const firmwareDir = await getFirmwareDir(worker, link);
    const firmwarePath = `${firmwareDir}/${FIRMWARE_FILENAME}`;

    test.is(firmwareDir !== '', true, 'firmwareDir path should not be empty');
    test.comment(`Firmware path: ${firmwarePath}`);

    const fileExists = await worker.executeCommandInHostOS(
        `test -f ${firmwarePath} && echo "exists" || echo "missing"`,
        link,
    );

    test.is(fileExists.trim(), 'exists', 'Firmware file should exist');
    const content = await worker.executeCommandInHostOS(
        `cat ${firmwarePath}`,
        link,
    );
    test.is(content.trim(), 'balena', 'Firmware file should contain magic string');
};

/**
 * Verify firmware container state: volume exists, config.json is set, service has run
 */
const verifyFirmwareContainerState = async (worker, link, test) => {
    test.comment('Verifying firmware container state...');

    // Check that volume exists
    const firmwareDir = await getFirmwareDir(worker, link);
    test.is(firmwareDir !== '', true, 'Firmware volume should exist');
    test.comment(`Firmware directory: "${firmwareDir}"`);

    // Check config.json has extraFirmwareVol set
    const configValue = await getConfigExtraFirmwareVol(worker, link);
    test.is(configValue, VOLUME_NAME, 'config.json should contain the correct volume name');
    test.comment(`config.json extraFirmwareVol: "${configValue}"`);

    // Check that service has run successfully
    const result = await worker.executeCommandInHostOS(
        `systemctl show os-extra-firmware.service --property=Result --value`,
        link,
    );
    test.is(result.trim(), 'success', 'os-extra-firmware.service should have run successfully');

    // Verify sysfs path is set
    await verifySysfsPath(worker, link, test);
};

/**
 * Test that firmware loading fails without extra-firmware container
 */
const testFirmwareNotFound = async (worker, link, test) => {
    test.comment('Requesting firmware before the extra-firmware container (expect failure)...');

    const { code, content } = await requestFirmware(worker, link);
    test.is(code, '0', 'The test_firmware module should load');
    test.is(content, '', 'Firmware should NOT be found');
};

/**
 * Test that firmware loading succeeds with configuration
 */
const testFirmwareFound = async (worker, link, test) => {
    test.comment('Requesting firmware from the extra path (expect success)...');

    const { code, content } = await requestFirmware(worker, link);
    test.is(code, '0', 'The test_firmware module should load');
    test.is(content, 'balena', 'Firmware content should be verified');
};

/**
 * Verify kernel cmdline has firmware_class.path after reboot
 */
const verifyKernelCmdline = async (worker, link, test) => {
    test.comment('Verifying firmware_class.path in kernel cmdline...');

    const firmwareDir = await getFirmwareDir(worker, link);
    const expectedParam = `firmware_class.path=${firmwareDir}`;

    const cmdline = await worker.executeCommandInHostOS(
        `cat /proc/cmdline`,
        link,
    );

    test.comment(`Kernel cmdline: ${cmdline.trim()}`);
    test.is(cmdline.includes(expectedParam), true, `Kernel cmdline should contain ${expectedParam}`);
};

/**
 * Verify sysfs path is set correctly
 */
const verifySysfsPath = async (worker, link, test) => {
    test.comment('Verifying sysfs firmware path...');

    const expectedPath = await getFirmwareDir(worker, link);
    const sysfsValue = await getSysfsFirmwareClassValue(worker, link);
    test.comment(`sysfs firmware path: "${sysfsValue}"`);
    test.is(sysfsValue, expectedPath, 'sysfs firmware path should be configured');
};

/**
 * Cleanup
 */
const cleanup = async (worker, link, test) => {
    test.comment('Cleaning up...');

    // Restore config.json
    await restoreConfig(worker, link, test);

    await worker.executeCommandInHostOS('rmmod test_firmware 2>/dev/null || true', link);

    // Remove containers and volumes
    await worker.executeCommandInHostOS(
        `balena rm -f $(balena ps -aqf name=${FIRMWARE_CONTAINER_NAME}) 2>/dev/null || true`,
        link,
    );
    await worker.executeCommandInHostOS(
        `balena volume rm ${VOLUME_NAME} 2>/dev/null || true`,
        link,
    );

    // Restart service to clear sysfs path
    await worker.executeCommandInHostOS(
        `systemctl restart os-extra-firmware.service || true`,
        link,
    );

    test.comment('Cleanup complete');
};

// ============================================================================
// Main test
// ============================================================================

module.exports = {
    title: 'Extra firmware test',
    run: async function(test) {
        const worker = this.context.get().worker;
        const link = this.link;

        try {
            // Backup config.json
            await backupConfig(worker, link, test);

            // Step 1: The file is not on the extra path yet, so the request fails.
            await testFirmwareNotFound(worker, link, test);

            // Step 2: Deploy firmware container
            test.comment('Pushing firmware container to device...');
            const firmwareContainerPath = path.join(__dirname, 'firmware-container');
            await worker.pushContainerToDUT(link, firmwareContainerPath, FIRMWARE_CONTAINER_NAME);

            // Step 3: Verify firmware container state (volume, config.json, service)
            await verifyFirmwareContainerState(worker, link, test);

            // Step 4: Verify the firmware file
            await verifyFirmware(worker, link, test);

            // Step 5: Request the firmware through test_firmware
            await testFirmwareFound(worker, link, test);

            if (this.suite.deviceType.slug == 'srd3-xavier') {
                test.comment('Skipping extra-firmware post-reboot test on Jetpack 4 Xavier AGX');
                return;
            }

            if (this.suite.deviceType.slug == 'generic-amd64' && isSecureBootEnabled()) {
                test.comment('Skipping extra-firmware post-reboot test on generic-amd64 with secure boot');
                return;
            }

            // Step 6: Reboot
            await worker.rebootDut(link);

            // Step 7: Verify kernel cmdline has firmware_class.path
            await verifyKernelCmdline(worker, link, test);

            // Step 8: Verify sysfs path is still set
            await verifySysfsPath(worker, link, test);

            // Step 9: Request the firmware again after reboot
            await testFirmwareFound(worker, link, test);
        } finally {
            await cleanup(worker, link, test);
        }
    },
};
