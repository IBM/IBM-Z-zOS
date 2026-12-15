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
# Create zCDI Server Instance Directories and Symlinks
#
#set ( $d = "$")

PROD_DIR="${instance-CYR_product_install_dir}"
CONFIG_DIR="${instance-CYR_config_dir}"
RUNTIME_DIR="${instance-CYR_runtime_dir}"
SERVER_NAME="${instance-CYR_server_name}"

SERVER_CONFIG_PATH="${d}{CONFIG_DIR}/servers/${d}{SERVER_NAME}"

echo "=================================================================="
echo "Creating Directory Hierarchy for Server: ${instance-CYR_server_name}"
echo "=================================================================="

# Config side only - Liberty manages its own runtime output directory
# under ${WLP_OUTPUT_DIR}/${server.name} — do NOT pre-create it here.
mkdir -p "${d}{SERVER_CONFIG_PATH}/configDropins/overrides" || { echo "ERROR: Failed to create server instance directories."; exit 8; }
mkdir -p "${d}{SERVER_CONFIG_PATH}/workarea" || { echo "ERROR: Failed to create server instance directories."; exit 8; }
mkdir -p "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/report" || { echo "ERROR: Failed to create server instance directories."; exit 8; }

echo "------------------------------------------------------------------"
echo "Setting ownership and permissions for ${instance-CYR_liberty_user_id}:${instance-CYR_liberty_group}"
echo "------------------------------------------------------------------"

chown "${instance-CYR_liberty_user_id}:${instance-CYR_liberty_group}" "${d}{CONFIG_DIR}" "${d}{CONFIG_DIR}/servers" "${d}{SERVER_CONFIG_PATH}" "${d}{SERVER_CONFIG_PATH}/configDropins" "${d}{SERVER_CONFIG_PATH}/configDropins/overrides" "${d}{SERVER_CONFIG_PATH}/workarea" "${d}{RUNTIME_DIR}" "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}" "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/report" || { echo "ERROR: Failed to set ownership."; exit 8; }
chmod 775 "${d}{CONFIG_DIR}" "${d}{CONFIG_DIR}/servers" "${d}{SERVER_CONFIG_PATH}" "${d}{SERVER_CONFIG_PATH}/configDropins" "${d}{SERVER_CONFIG_PATH}/configDropins/overrides" "${d}{SERVER_CONFIG_PATH}/workarea" "${d}{RUNTIME_DIR}" "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}" "${d}{RUNTIME_DIR}/${d}{SERVER_NAME}/report" || { echo "ERROR: Failed to set permissions."; exit 8; }

echo "Created:"
echo "  - ${d}{SERVER_CONFIG_PATH}"

echo "------------------------------------------------------------------"
echo "Creating Symbolic Links to Immutable Base (${instance-CYR_product_install_dir}/base)"
echo "------------------------------------------------------------------"

cd "${d}{SERVER_CONFIG_PATH}" || exit 8

rm -f server.xml apps

echo "Linking server.xml -> ${instance-CYR_product_install_dir}/base/server.xml"
ln -s "${d}{PROD_DIR}/base/server.xml" server.xml
if [ ${d}? -ne 0 ]; then
    echo "ERROR: Failed to link server.xml"
    exit 8
fi

echo "Linking apps/ -> ${instance-CYR_product_install_dir}/base/apps"
ln -s "${d}{PROD_DIR}/base/apps" apps
if [ ${d}? -ne 0 ]; then
    echo "ERROR: Failed to link apps directory"
    exit 8
fi

echo "=================================================================="
echo "Liberty directory hierarchy and symlinks successfully established."
echo "=================================================================="
exit 0
