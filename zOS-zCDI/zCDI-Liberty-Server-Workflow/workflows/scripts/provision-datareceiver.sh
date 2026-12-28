#!/bin/sh
#
# /*                                                                   */
# /* Copyright 2026 IBM Corp.                                          */
# /*                                                                   */
# /* Licensed under the Apache License, Version 2.0 (the "License");   */
# /* you may not use this file except in compliance with the License.  */
# /* You may obtain a copy of the License at                           */
# /*                                                                   */
# /* http://www.apache.org/licenses/LICENSE-2.0                        */
# /*                                                                   */
# /* Unless required by applicable law or agreed to in writing,        */
# /* software distributed under the License is distributed on an       */
# /* "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND,      */
# /* either express or implied. See the License for the specific       */
# /* language governing permissions and limitations under the License. */
# /*                                                                   */
#
# Provision CDP Data Receiver Writable Instance Directory
#
#set ( $d = "$")

PROD_DIR="${instance-CYR_product_install_dir}"
RUNTIME_DIR="${instance-CYR_runtime_dir}"
DR_DIR="${d}{RUNTIME_DIR}/DR"
DR_PORT="${instance-CYR_cdp_data_receiver_port}"
JAVA_HOME_PATH="${instance-CYR_java_home}"
ENABLE_TRACE_SSL="${instance-CYR_cdp_enable_trace_ssl}"
LIBERTY_USER="${instance-CYR_liberty_user_id}"
LIBERTY_GROUP="${instance-CYR_liberty_group}"

DR_BASE="${d}{PROD_DIR}/base/DR"

echo "=================================================================="
echo "Provisioning CDP Data Receiver Instance"
echo "  Source (SMP/E base): ${d}{DR_BASE}"
echo "  Target (Instance):   ${d}{DR_DIR}"
echo "  Listening Port:      ${d}{DR_PORT}"
echo "=================================================================="

# ------------------------------------------------------------------------------
# 1. Validate SMP/E Base Source Directory
# ------------------------------------------------------------------------------
if [ ! -d "${d}{DR_BASE}" ]; then
    echo "ERROR: SMP/E Data Receiver base directory not found: ${d}{DR_BASE}"
    exit 8
fi

if [ ! -f "${d}{DR_BASE}/DataReceiver.jar" ]; then
    echo "ERROR: DataReceiver.jar missing in ${d}{DR_BASE}"
    exit 8
fi

# ------------------------------------------------------------------------------
# 2. Create Writable Instance Directory Hierarchy
# ------------------------------------------------------------------------------
echo "Creating Data Receiver instance directories..."
mkdir -p "${d}{DR_DIR}/outputs" || { echo "ERROR: Failed to create directories under ${d}{DR_DIR}"; exit 8; }
mkdir -p "${d}{DR_DIR}/staging" || { echo "ERROR: Failed to create directories under ${d}{DR_DIR}"; exit 8; }
mkdir -p "${d}{DR_DIR}/logs" || { echo "ERROR: Failed to create directories under ${d}{DR_DIR}"; exit 8; }

echo "Setting ownership and permissions on Data Receiver instance directories..."
chown "${d}{LIBERTY_USER}:${d}{LIBERTY_GROUP}" "${d}{DR_DIR}" "${d}{DR_DIR}/outputs" "${d}{DR_DIR}/staging" "${d}{DR_DIR}/logs" || { echo "ERROR: Failed to set ownership on Data Receiver directories."; exit 8; }
chmod 766 "${d}{DR_DIR}" "${d}{DR_DIR}/outputs" "${d}{DR_DIR}/staging" "${d}{DR_DIR}/logs" || { echo "ERROR: Failed to set permissions on Data Receiver directories."; exit 8; }
echo "OK"

# ------------------------------------------------------------------------------
# 3. Create Symbolic Links to Read-Only SMP/E Base Assets
# ------------------------------------------------------------------------------
echo "Creating symbolic links to SMP/E base binaries and scripts..."
cd "${d}{DR_DIR}" || exit 8

# Clean stale symlinks
rm -f DataReceiver.jar DynamicLogging.jar DataReceiver.sh ZDataReceiver.sh ZTagFiles.sh setupDataReceiverTLS.sh setupDRTraceTLS.sh importCertificate.sh importServiceFile.sh migrateDataReceiverTLS.sh

LINK_FAIL=0
ln -sf "${d}{DR_BASE}/DataReceiver.jar" DataReceiver.jar || LINK_FAIL=1
ln -sf "${d}{DR_BASE}/DynamicLogging.jar" DynamicLogging.jar || LINK_FAIL=1

for s in ZDataReceiver.sh ZTagFiles.sh DataReceiver.sh setupDataReceiverTLS.sh setupDRTraceTLS.sh importCertificate.sh importServiceFile.sh migrateDataReceiverTLS.sh; do
    if [ -f "${d}{DR_BASE}/${d}{s}" ]; then
        ln -sf "${d}{DR_BASE}/${d}{s}" "${d}{s}" || LINK_FAIL=1
    fi
done

if [ ${d}{LINK_FAIL} -ne 0 ]; then
    echo "ERROR: Failed to create symbolic links to ${d}{DR_BASE}"
    exit 8
fi
echo "OK"

# ------------------------------------------------------------------------------
# 4. Generate cdpdr.properties from Skeleton
# ------------------------------------------------------------------------------
echo "Generating cdpdr.properties..."
if [ ! -f "${d}{DR_BASE}/cdpdr.properties" ]; then
    echo "ERROR: Skeleton not found: ${d}{DR_BASE}/cdpdr.properties"
    exit 8
fi

sedstring="s#^port *=.*#port = ${d}{DR_PORT}#g;"
sedstring="${d}{sedstring} s#^JAVA_HOME *=.*#JAVA_HOME = \"${d}{JAVA_HOME_PATH}\"#g;"
sedstring="${d}{sedstring} s#^CDPDR_HOME *=.*#CDPDR_HOME = \"${d}{DR_DIR}\"#g;"
sedstring="${d}{sedstring} s#^CDPDR_PATH *=.*#CDPDR_PATH = \"${d}{DR_DIR}/outputs\"#g;"
sedstring="${d}{sedstring} s#^enable_trace_ssl *=.*#enable_trace_ssl = ${d}{ENABLE_TRACE_SSL}#g;"
sedstring="${d}{sedstring} s#^csv_headers *=.*#csv_headers = y#g;"
sedstring="${d}{sedstring} s#^fileSizeThreshold *=.*#fileSizeThreshold = 10GB#g;"

# Work from an untagged copy with auto-conversion OFF, so the skeleton bytes are read
# exactly as stored whatever tag it carries. The skeleton ships as ASCII (ISO8859-1):
# convert to EBCDIC for sed, then back to ISO8859-1 to match the DR bundle.
SKEL="${d}{DR_DIR}/cdpdr.skel"
(
    export _BPXK_AUTOCVT=OFF
    cp "${d}{DR_BASE}/cdpdr.properties" "${d}{SKEL}" &&
    chtag -r "${d}{SKEL}" &&
    iconv -f ISO8859-1 -t IBM-1047 "${d}{SKEL}" > "${d}{SKEL}.ebc" &&
    sed -e "${d}{sedstring}" "${d}{SKEL}.ebc" > "${d}{SKEL}.out" &&
    iconv -f IBM-1047 -t ISO8859-1 "${d}{SKEL}.out" > "${d}{DR_DIR}/cdpdr.properties" &&
    iconv -f ISO8859-1 -t IBM-1047 "${d}{DR_DIR}/cdpdr.properties" > "${d}{SKEL}.chk" &&
    grep -q "^port = ${d}{DR_PORT}" "${d}{SKEL}.chk" &&
    grep -q "^fileSizeThreshold" "${d}{SKEL}.chk"
)
GEN_RC=${d}?
rm -f "${d}{SKEL}" "${d}{SKEL}.ebc" "${d}{SKEL}.out" "${d}{SKEL}.chk"
if [ ${d}{GEN_RC} -ne 0 ]; then
    echo "ERROR: Failed to generate ${d}{DR_DIR}/cdpdr.properties"
    exit 8
fi
chtag -tc ISO8859-1 "${d}{DR_DIR}/cdpdr.properties" || { echo "ERROR: Failed to tag ${d}{DR_DIR}/cdpdr.properties"; exit 8; }
echo "OK"

# ------------------------------------------------------------------------------
# 5. Copy Log4j2 Configuration Files (Zlog4j2.xml / log4j2.xml)
# ------------------------------------------------------------------------------
echo "Copying log4j2 configuration..."
if [ -f "${d}{DR_BASE}/Zlog4j2.xml" ]; then
    cp "${d}{DR_BASE}/Zlog4j2.xml" "${d}{DR_DIR}/Zlog4j2.xml" || { echo "ERROR: Failed to copy Zlog4j2.xml"; exit 8; }
fi

if [ -f "${d}{DR_BASE}/log4j2.xml" ]; then
    cp "${d}{DR_BASE}/log4j2.xml" "${d}{DR_DIR}/log4j2.xml" || { echo "ERROR: Failed to copy log4j2.xml"; exit 8; }
fi
echo "OK"

# ------------------------------------------------------------------------------
# 6. Copy jvm.options
# ------------------------------------------------------------------------------
echo "Copying jvm.options..."
if [ -f "${d}{DR_BASE}/jvm.options" ]; then
    cp "${d}{DR_BASE}/jvm.options" "${d}{DR_DIR}/jvm.options" || { echo "ERROR: Failed to copy jvm.options"; exit 8; }
    echo "OK"
fi

# ------------------------------------------------------------------------------
# 7. Set Ownership and Permissions
# ------------------------------------------------------------------------------
echo "Setting ownership and permissions on ${d}{DR_DIR}..."

# Real files and directories only. Do not use -R as it would follow symlinks into the
# read-only SMP/E base and change ownership and mode of the base files.
# find returns 0 even when -exec fails, so print every path where the command failed.
CHOWN_FAILED=${d}(find "${d}{DR_DIR}" ! -type l ! -exec chown "${d}{LIBERTY_USER}:${d}{LIBERTY_GROUP}" {} \; -print)
if [ -n "${d}{CHOWN_FAILED}" ]; then
    echo "ERROR: Failed to set ownership on:"
    echo "${d}{CHOWN_FAILED}"
    exit 8
fi

CHMOD_FAILED=${d}(find "${d}{DR_DIR}" ! -type l ! -exec chmod 766 {} \; -print)
if [ -n "${d}{CHMOD_FAILED}" ]; then
    echo "ERROR: Failed to set permissions on:"
    echo "${d}{CHMOD_FAILED}"
    exit 8
fi

echo "=================================================================="
echo "CDP Data Receiver successfully provisioned:"
echo "  Instance Directory : ${d}{DR_DIR} [766]"
echo "  Outputs Directory  : ${d}{DR_DIR}/outputs [766]"
echo "  Staging Directory  : ${d}{DR_DIR}/staging [766]"
echo "  Logs Directory     : ${d}{DR_DIR}/logs [766]"
echo "  Ownership          : ${d}{LIBERTY_USER}:${d}{LIBERTY_GROUP}"
echo "  Port               : ${d}{DR_PORT}"
echo "=================================================================="

# ------------------------------------------------------------------------------
# 8. Start and Verify Data Receiver Service
# ------------------------------------------------------------------------------
echo "=================================================================="
echo "Starting CDP Data Receiver on port ${d}{DR_PORT}..."
echo "=================================================================="

cd "${d}{DR_DIR}" || exit 8

export _BPXK_AUTOCVT=ON

# Run ZTagFiles.sh if available
if [ -f "${d}{DR_DIR}/ZTagFiles.sh" ]; then
    bash ./ZTagFiles.sh
fi

# Determine startup script (prefer ZDataReceiver.sh on z/OS)
if [ -f "${d}{DR_DIR}/ZDataReceiver.sh" ]; then
    DR_CMD="ZDataReceiver.sh"
else
    DR_CMD="DataReceiver.sh"
fi

# If already running on this port, stop it cleanly
bash ./${d}{DR_CMD} status >/dev/null 2>&1
if [ ${d}? -eq 0 ]; then
    echo "Existing Data Receiver process detected on port ${d}{DR_PORT} -- restarting..."
    bash ./${d}{DR_CMD} stop
    sleep 3
fi

bash ./${d}{DR_CMD} start
START_RC=${d}?

if [ ${d}{START_RC} -ne 0 ]; then
    echo "ERROR: Failed to start CDP Data Receiver on port ${d}{DR_PORT}."
    if [ -f "${d}{DR_DIR}/nohup.out" ]; then
        echo "nohup.out output:"
        cat "${d}{DR_DIR}/nohup.out"
    fi
    exit 8
fi

echo "Verifying Data Receiver process status..."
bash ./${d}{DR_CMD} status
STATUS_RC=${d}?

if [ ${d}{STATUS_RC} -ne 0 ]; then
    echo "ERROR: Data Receiver is not running after startup."
    exit 8
fi

echo "=================================================================="
echo "CDP Data Receiver is ACTIVE and listening on port ${d}{DR_PORT}."
echo "=================================================================="
exit 0
