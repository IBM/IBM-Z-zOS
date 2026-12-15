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
# Generate bootstrap.properties, server.env, jvm.options, java.security
#
# Reads skeleton files from SMP/E base and writes customer-specific
# output into the server instance directory.
#
#set ( $d = "$")

PROD_DIR="${instance-CYR_product_install_dir}"
CONFIG_DIR="${instance-CYR_config_dir}"
RUNTIME_DIR="${instance-CYR_runtime_dir}"
SERVER_NAME="${instance-CYR_server_name}"
STC_USER="${instance-CYR_liberty_user_id}"
STC_GROUP="${instance-CYR_liberty_group}"

BASE_DIR="${d}{PROD_DIR}/base"
TARGET_DIR="${d}{CONFIG_DIR}/servers/${d}{SERVER_NAME}"

echo "=================================================================="
echo "Generating Server Configurations"
echo "  Source (SMP/E base): ${d}{BASE_DIR}"
echo "  Target (instance):   ${d}{TARGET_DIR}"
echo "=================================================================="

if [ ! -d "${d}{BASE_DIR}" ]; then
    echo "ERROR: SMP/E base directory not found: ${d}{BASE_DIR}"
    exit 8
fi

# ------------------------------------------------------------------------------
# bootstrap.properties
# ------------------------------------------------------------------------------
echo "Writing bootstrap.properties..."
if [ ! -f "${d}{BASE_DIR}/bootstrap.properties" ]; then
    echo "ERROR: Skeleton not found: ${d}{BASE_DIR}/bootstrap.properties"
    exit 8
fi

sedstring="s#com.ibm.ws.zos.core.angelName=.*#com.ibm.ws.zos.core.angelName=${instance-CYR_angel_proc_name}#g;"

sed -e "${d}{sedstring}" "${d}{BASE_DIR}/bootstrap.properties" > "${d}{TARGET_DIR}/bootstrap.properties"
if [ ${d}? -ne 0 ]; then echo "ERROR: Failed to write bootstrap.properties"; exit 8; fi
chtag -t -c IBM-1047 "${d}{TARGET_DIR}/bootstrap.properties" || { echo "ERROR: Failed to tag bootstrap.properties"; exit 8; }
echo "OK"

# ------------------------------------------------------------------------------
# server.env
# ------------------------------------------------------------------------------
echo "Writing server.env..."
if [ ! -f "${d}{BASE_DIR}/server.env" ]; then
    echo "ERROR: Skeleton not found: ${d}{BASE_DIR}/server.env"
    exit 8
fi

# Determine keyring scheme dynamically based on keyStore type
if [ "${instance-CYR_keyring_type}" = "JCERACFKS" ]; then
    KEYRING_SCHEME="safkeyringjce"
else
    KEYRING_SCHEME="safkeyringjcehybrid"
fi

sedstring="s#JAVA_HOME=.*#JAVA_HOME=${instance-CYR_java_home}#g;"
sedstring="${d}{sedstring} s#WLP_USER_DIR=.*#WLP_USER_DIR=${instance-CYR_config_dir}#g;"
sedstring="${d}{sedstring} s#WLP_OUTPUT_DIR=.*#WLP_OUTPUT_DIR=${instance-CYR_runtime_dir}#g;"
sedstring="${d}{sedstring} s#HTTPS_PORT=.*#HTTPS_PORT=${instance-CYR_https_port}#g;"
sedstring="${d}{sedstring} s#HTTP_PORT=.*#HTTP_PORT=${instance-CYR_http_port}#g;"
sedstring="${d}{sedstring} s#KEYSTORE_LOCATION=.*#KEYSTORE_LOCATION=${KEYRING_SCHEME}://${instance-CYR_liberty_user_id}/${instance-CYR_keyring_name}#g;"
sedstring="${d}{sedstring} s#KEYSTORE_TYPE=.*#KEYSTORE_TYPE=${instance-CYR_keyring_type}#g;"
sedstring="${d}{sedstring} s#SSL_PROTOCOL=.*#SSL_PROTOCOL=${instance-CYR_ssl_protocol}#g;"
sedstring="${d}{sedstring} s#SAF_REALM=.*#SAF_REALM=${instance-CYR_saf_realm}#g;"
sedstring="${d}{sedstring} s#SAF_PROFILE_PREFIX=.*#SAF_PROFILE_PREFIX=${instance-CYR_saf_profile_prefix}#g;"
sedstring="${d}{sedstring} s#RACF_ADMIN_GROUP=.*#RACF_ADMIN_GROUP=${instance-CYR_racf_admin_group}#g;"
sedstring="${d}{sedstring} s#RACF_USER_GROUP=.*#RACF_USER_GROUP=${instance-CYR_racf_user_group}#g;"
sedstring="${d}{sedstring} s#ZOS_ANGEL_NAME=.*#ZOS_ANGEL_NAME=${instance-CYR_angel_proc_name}#g;"
sedstring="${d}{sedstring} s#JWT_SYSTEM_URL=.*#JWT_SYSTEM_URL=${instance-CYR_hostname}#g;"
sedstring="${d}{sedstring} s#JWT_KEY_ALIAS=.*#JWT_KEY_ALIAS=${instance-CYR_jwt_key_alias}#g;"
sedstring="${d}{sedstring} s#JWT_SIGN_ALGORITHM=.*#JWT_SIGN_ALGORITHM=${instance-CYR_jwt_sign_algorithm}#g;"
sedstring="${d}{sedstring} s#API_DB_HOST=.*#API_DB_HOST=PLACEHOLDER#g;"
sedstring="${d}{sedstring} s#API_DB_PORT=.*#API_DB_PORT=PLACEHOLDER#g;"
sedstring="${d}{sedstring} s#CRYPTO_DB_NAME=.*#CRYPTO_DB_NAME=PLACEHOLDER#g;"
sedstring="${d}{sedstring} s#API_DB_USER=.*#API_DB_USER=PLACEHOLDER#g;"
sedstring="${d}{sedstring} s#API_DB_PASSWD=.*#API_DB_PASSWD=PLACEHOLDER#g;"
sedstring="${d}{sedstring} s#DB2_DRIVER_PATH=.*#DB2_DRIVER_PATH=${instance-CYR_db2_driver_path}#g;"
sedstring="${d}{sedstring} s#ZOS_ENCRYPTION_KEY_LABEL=.*#ZOS_ENCRYPTION_KEY_LABEL=${instance-CYR_aes_encryption_key_label}#g;"
sedstring="${d}{sedstring} s#IDM_SCHEMA=.*#IDM_SCHEMA=${instance-CYR_idm_schema}#g;"
sedstring="${d}{sedstring} s#CRYPTO_DISCOVERY_URL_PRIVATE=.*#CRYPTO_DISCOVERY_URL_PRIVATE=http://localhost:${instance-CYR_http_port}#g;"
sedstring="${d}{sedstring} s#CRYPTO_INSIGHTS_URL_PRIVATE=.*#CRYPTO_INSIGHTS_URL_PRIVATE=http://localhost:${instance-CYR_http_port}#g;"
sedstring="${d}{sedstring} s#ADAPTER_NETWORK_URL=.*#ADAPTER_NETWORK_URL=http://localhost:${instance-CYR_http_port}/adaptors#g;"
sedstring="${d}{sedstring} s#CRYPTO_ADAPTER_URL_PRIVATE=.*#CRYPTO_ADAPTER_URL_PRIVATE=http://localhost:${instance-CYR_http_port}/crypto#g;"
sedstring="${d}{sedstring} s#REPORT_PATH=.*#REPORT_PATH=${instance-CYR_runtime_dir}/${instance-CYR_server_name}/report#g;"

DR_DIR="${d}{RUNTIME_DIR}/DR"

sedstring="${d}{sedstring} s#CDP_INPUT_DIRECTORY=.*#CDP_INPUT_DIRECTORY=${d}{DR_DIR}/outputs#g;"
sedstring="${d}{sedstring} s#CDP_STAGING_DIRECTORY=.*#CDP_STAGING_DIRECTORY=${d}{DR_DIR}/staging#g;"

sed -e "${d}{sedstring}" "${d}{BASE_DIR}/server.env" > "${d}{TARGET_DIR}/server.env"
if [ ${d}? -ne 0 ]; then echo "ERROR: Failed to write server.env"; exit 8; fi
chtag -t -c IBM-1047 "${d}{TARGET_DIR}/server.env" || { echo "ERROR: Failed to tag server.env"; exit 8; }
echo "OK"

# ------------------------------------------------------------------------------
# jvm.options
# ------------------------------------------------------------------------------
echo "Writing jvm.options..."
if [ ! -f "${d}{BASE_DIR}/jvm.options" ]; then
    echo "ERROR: Skeleton not found: ${d}{BASE_DIR}/jvm.options"
    exit 8
fi

sedstring="s#-Xms=.*#-Xms${instance-CYR_jvm_heap_min}#g;"
sedstring="${d}{sedstring} s#-Xmx=.*#-Xmx${instance-CYR_jvm_heap_max}#g;"
sedstring="${d}{sedstring} s#-Djava.security.properties=.*#-Djava.security.properties=${instance-CYR_config_dir}/servers/${instance-CYR_server_name}/java.security#g;"
sedstring="${d}{sedstring} s#-Dcom.ibm.crypto.provider.DoHWCCA=.*#-Dcom.ibm.crypto.provider.DoHWCCA=${instance-CYR_jvm_hwcca_enabled}#g;"

sed -e "${d}{sedstring}" "${d}{BASE_DIR}/jvm.options" > "${d}{TARGET_DIR}/jvm.options"
if [ ${d}? -ne 0 ]; then echo "ERROR: Failed to write jvm.options"; exit 8; fi
chtag -t -c IBM-1047 "${d}{TARGET_DIR}/jvm.options" || { echo "ERROR: Failed to tag jvm.options"; exit 8; }
echo "OK"

# ------------------------------------------------------------------------------
# java.security - copied as-is, no substitution needed
# ------------------------------------------------------------------------------
echo "Copying java.security..."
if [ ! -f "${d}{BASE_DIR}/java.security" ]; then
    echo "ERROR: Skeleton not found: ${d}{BASE_DIR}/java.security"
    exit 8
fi

cp "${d}{BASE_DIR}/java.security" "${d}{TARGET_DIR}/java.security"
if [ ${d}? -ne 0 ]; then echo "ERROR: Failed to copy java.security"; exit 8; fi
chtag -t -c IBM-1047 "${d}{TARGET_DIR}/java.security" || { echo "ERROR: Failed to tag java.security"; exit 8; }
echo "OK"

# ------------------------------------------------------------------------------
# Set permissions on config files only
# Directories already owned and permissioned by create-dirs-and-symlinks.sh
# ------------------------------------------------------------------------------
echo "Setting config file permissions (${d}{STC_USER}:${d}{STC_GROUP})..."

for f in bootstrap.properties server.env jvm.options java.security; do
    chown "${d}{STC_USER}:${d}{STC_GROUP}" "${d}{TARGET_DIR}/${d}{f}" || { echo "ERROR: Failed to set ownership on ${d}{TARGET_DIR}/${d}{f}"; exit 8; }
    chmod 600 "${d}{TARGET_DIR}/${d}{f}" || { echo "ERROR: Failed to set permissions on ${d}{TARGET_DIR}/${d}{f}"; exit 8; }
done

echo "=================================================================="
echo "Configuration files generated and secured successfully."
echo "  bootstrap.properties : ${d}{TARGET_DIR}/bootstrap.properties"
echo "  server.env           : ${d}{TARGET_DIR}/server.env"
echo "  jvm.options          : ${d}{TARGET_DIR}/jvm.options"
echo "  java.security        : ${d}{TARGET_DIR}/java.security"
echo "=================================================================="
exit 0
