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
# Pre-requisite Verification for zCDI Liberty Server
#
#set ( $d = "$")

PROD_DIR="${instance-CYR_product_install_dir}"
WLP_DIR="${instance-CYR_liberty_install_dir}"
JAVA_HOME="${instance-CYR_java_home}"
LIBERTY_USER="${instance-CYR_liberty_user_id}"
ANGEL_USER="${instance-CYR_angel_user_id}"
CONFIG_DIR="${instance-CYR_config_dir}"
RUNTIME_DIR="${instance-CYR_runtime_dir}"

echo "=================================================================="
echo "Starting zCDI Pre-requisite Validation"
echo "=================================================================="

ERRORS=0

printf "Checking product SMP/E base directory (${instance-CYR_product_install_dir})... "
if [ -d "${d}{PROD_DIR}/base" ] && [ -f "${d}{PROD_DIR}/base/server.xml" ]; then
    echo "OK"
else
    echo "FAILED"
    echo "  ERROR: ${d}{PROD_DIR}/base/server.xml was not found."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking SMP/E Data Receiver base directory (${instance-CYR_product_install_dir}/base/DR)... "
if [ -d "${d}{PROD_DIR}/base/DR" ] && [ -f "${d}{PROD_DIR}/base/DR/DataReceiver.jar" ]; then
    if [ -f "${d}{PROD_DIR}/base/DR/ZDataReceiver.sh" ] || [ -f "${d}{PROD_DIR}/base/DR/DataReceiver.sh" ]; then
        echo "OK"
    else
        echo "FAILED"
        echo "  ERROR: Data Receiver shell script (ZDataReceiver.sh or DataReceiver.sh) missing under ${d}{PROD_DIR}/base/DR."
        ERRORS=${d}((ERRORS + 1))
    fi
else
    echo "FAILED"
    echo "  ERROR: Data Receiver base assets missing under ${d}{PROD_DIR}/base/DR."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking WebSphere Liberty installation (${instance-CYR_liberty_install_dir})... "
if [ -d "${d}{WLP_DIR}/lib" ] && [ -f "${d}{WLP_DIR}/lib/native/zos/s390x/bbgzsrv" ]; then
    echo "OK"
else
    echo "FAILED"
    echo "  ERROR: Liberty native binary ${d}{WLP_DIR}/lib/native/zos/s390x/bbgzsrv not found."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking 64-bit Java runtime (${instance-CYR_java_home})... "
if [ -x "${d}{JAVA_HOME}/bin/java" ]; then
    JAVA_VER=${d}("${d}{JAVA_HOME}/bin/java" -version 2>&1 | head -n 1)
    echo "OK (${d}{JAVA_VER})"
else
    echo "FAILED"
    echo "  ERROR: ${d}{JAVA_HOME}/bin/java is missing or not executable."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking RACF OMVS segment for ${instance-CYR_liberty_user_id}... "
id "${d}{LIBERTY_USER}" >/dev/null 2>&1
if [ ${d}? -eq 0 ]; then
    echo "OK"
else
    echo "WARNING: User ${d}{LIBERTY_USER} not found in OMVS segment or insufficient permissions to query."
fi

printf "Checking RACF OMVS segment for ${instance-CYR_angel_user_id}... "
id "${d}{ANGEL_USER}" >/dev/null 2>&1
if [ ${d}? -eq 0 ]; then
    echo "OK"
else
    echo "WARNING: User ${d}{ANGEL_USER} not found in OMVS segment or insufficient permissions to query."
fi

printf "Checking config zFS is mounted (${instance-CYR_config_dir})... "
if [ -d "${d}{CONFIG_DIR}" ] && df "${d}{CONFIG_DIR}" 2>/dev/null | grep -q "${d}{CONFIG_DIR}"; then
    echo "OK"
else
    echo "FAILED"
    echo "  ERROR: ${d}{CONFIG_DIR} is not mounted."
    echo "  Allocate and mount the config zFS dataset before running this workflow."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking runtime zFS is mounted (${instance-CYR_runtime_dir})... "
if [ -d "${d}{RUNTIME_DIR}" ] && df "${d}{RUNTIME_DIR}" 2>/dev/null | grep -q "${d}{RUNTIME_DIR}"; then
    echo "OK"
else
    echo "FAILED"
    echo "  ERROR: ${d}{RUNTIME_DIR} is not mounted."
    echo "  Allocate and mount the runtime zFS dataset before running this workflow."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking write access to config dir (${instance-CYR_config_dir})... "
if [ -w "${d}{CONFIG_DIR}" ]; then
    echo "OK"
else
    echo "FAILED"
    echo "  ERROR: ${d}{CONFIG_DIR} is not writable. Ensure ${d}{LIBERTY_USER} has write access."
    ERRORS=${d}((ERRORS + 1))
fi

printf "Checking write access to runtime dir (${instance-CYR_runtime_dir})... "
if [ -w "${d}{RUNTIME_DIR}" ]; then
    echo "OK"
else
    echo "FAILED"
    echo "  ERROR: ${d}{RUNTIME_DIR} is not writable. Ensure ${d}{LIBERTY_USER} has write access."
    ERRORS=${d}((ERRORS + 1))
fi

DB2_DRIVER="${instance-CYR_db2_driver_path}"
printf "Checking Db2 JDBC Driver (${instance-CYR_db2_driver_path})... "
if [ -f "${d}{DB2_DRIVER}" ]; then
    echo "OK"
else
    echo "WARNING: ${d}{DB2_DRIVER} not found on local path. Verify path is accessible at runtime."
fi

echo "=================================================================="
if [ ${d}{ERRORS} -gt 0 ]; then
    echo "Validation completed with ${d}{ERRORS} ERROR(S). Aborting."
    exit 8
else
    echo "All prerequisite checks PASSED."
    exit 0
fi
