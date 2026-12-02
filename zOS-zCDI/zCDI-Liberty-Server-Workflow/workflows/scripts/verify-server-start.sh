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
# Server Health and Startup Verification
#
#set ( $d = "$")
#set ( $ss = "//")

RUNTIME_DIR="${instance-CYR_runtime_dir}"
SERVER_NAME="${instance-CYR_server_name}"
HTTPS_PORT="${instance-CYR_https_port}"

# Check Liberty default runtime path: ${RUNTIME_DIR}/${SERVER_NAME}/logs/messages.log
# Fallback to alternate path: ${RUNTIME_DIR}/servers/${SERVER_NAME}/logs/messages.log
if [ -d "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}" ]; then
    LOG_FILE="${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/logs/messages.log"
elif [ -d "${d}{RUNTIME_DIR}/servers/${d}{SERVER_NAME}" ]; then
    LOG_FILE="${d}{RUNTIME_DIR}/servers/${d}{SERVER_NAME}/logs/messages.log"
else
    LOG_FILE="${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/logs/messages.log"
fi

echo "=================================================================="
echo "Verifying Server Startup: ${instance-CYR_server_name}"
echo "=================================================================="

# Wait up to 30 seconds for log file creation if server was just started
WAITED=0
while [ ! -f "${d}{LOG_FILE}" ] && [ ${d}{WAITED} -lt 30 ]; do
    echo "Waiting for ${d}{LOG_FILE} to be created... (${d}{WAITED}s elapsed)"
    sleep 5
    WAITED=`expr ${d}{WAITED} + 5`
done

# Check both potential locations once waiting completes
if [ ! -f "${d}{LOG_FILE}" ]; then
    if [ -f "${d}{RUNTIME_DIR}/servers/${d}{SERVER_NAME}/logs/messages.log" ]; then
        LOG_FILE="${d}{RUNTIME_DIR}/servers/${d}{SERVER_NAME}/logs/messages.log"
    elif [ -f "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/logs/messages.log" ]; then
        LOG_FILE="${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/logs/messages.log"
    fi
fi

if [ ! -f "${d}{LOG_FILE}" ]; then
    echo "WARNING: Log file was not found after waiting ${d}{WAITED}s."
    echo "Checked locations:"
    echo "  - ${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/logs/messages.log"
    echo "  - ${d}{RUNTIME_DIR}/servers/${d}{SERVER_NAME}/logs/messages.log"
    echo "Please ensure the Liberty server STC was started using:"
    echo "  /S ${instance-CYR_server_proc_name},PARMS='${instance-CYR_server_name}'"
    echo "Check SDSF / syslog for STC job status, then re-run this step."
    exit 8
fi

echo "Inspecting ${d}{LOG_FILE} for startup readiness..."
echo "------------------------------------------------------------------"

# Wait up to 60 seconds for readiness message CWWKF0011I
TIMEOUT=60
ELAPSED=0
READY=0

while [ ${d}{ELAPSED} -lt ${d}{TIMEOUT} ]; do
    if grep -q "CWWKF0011I" "${d}{LOG_FILE}"; then
        READY=1
        break
    elif grep -q "CWWKF0029E" "${d}{LOG_FILE}"; then
        echo "ERROR: Server reported feature/application launch errors (CWWKF0029E)."
        echo "Recent messages from log:"
        grep -E "CWWKF|CWWKE|CWPKI" "${d}{LOG_FILE}" | tail -n 10
        exit 8
    fi
    echo "Waiting for server ready message CWWKF0011I... (${d}{ELAPSED}s / ${d}{TIMEOUT}s)"
    sleep 5
    ELAPSED=`expr ${d}{ELAPSED} + 5`
done

if [ ${d}{READY} -eq 1 ]; then
    echo "SUCCESS: WebSphere Liberty server ${d}{SERVER_NAME} is active and ready!"
    grep "CWWKF0011I" "${d}{LOG_FILE}" | tail -n 1
    echo ""
    echo "=================================================================="
    echo "zCDI Web UI Access URL:"
    echo "https:${ss}${instance-CYR_hostname}:${d}{HTTPS_PORT}/zcdi-ui/"
    echo "=================================================================="
    exit 0
else
    echo "WARNING: CWWKF0011I was not detected within ${d}{TIMEOUT} seconds."
    echo "The server may still be initializing or encountered an issue."
    echo "Recent log output:"
    tail -n 15 "${d}{LOG_FILE}"
    echo ""
    echo "Check SDSF for the server STC job log or inspect ${d}{LOG_FILE} directly."
    exit 8
fi
