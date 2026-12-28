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
# configure-db2.sh
#
# Patches DB2 connection fields and AES-encoded password directly into
# server.env in the server instance config directory.
#
# Runs AFTER generate-configs.sh (Step 4a) — server.env already exists
# with PLACEHOLDER values for all DB2 fields.
# Does NOT touch any SMP/E base files.
#
#set ( $d = "$")

CONFIG_DIR="${instance-CYR_config_dir}"
SERVER_NAME="${instance-CYR_server_name}"
SERVER_ENV="${d}{CONFIG_DIR}/servers/${d}{SERVER_NAME}/server.env"

DB2_HOST="${instance-CYR_db2_host}"
DB2_PORT="${instance-CYR_db2_port}"
DB2_SUBSYSTEM="${instance-CYR_db2_subsystem}"
DB2_USER="${instance-CYR_db2_user}"
DB2_PASSWORD="${instance-CYR_db2_password}"

echo "=================================================================="
echo "Configuring DB2 Connection in server.env"
echo "  Target: ${d}{SERVER_ENV}"
echo "  DB2 Host   : ${d}{DB2_HOST}"
echo "  DB2 Port   : ${d}{DB2_PORT}"
echo "  DB2 Location: ${d}{DB2_SUBSYSTEM}"
echo "  DB2 User   : ${d}{DB2_USER}"
echo "  DB2 Password: (value suppressed)"
echo "=================================================================="

# Verify server.env exists (must have been created by Step 4a)
if [ ! -f "${d}{SERVER_ENV}" ]; then
    echo "ERROR: server.env not found: ${d}{SERVER_ENV}"
    echo "ERROR: Run Step 4a (generateServerConfigurations) before this step."
    exit 8
fi

# Verify the placeholders are present (confirms Step 4a wrote them)
if ! grep -q "API_DB_HOST=PLACEHOLDER" "${d}{SERVER_ENV}"; then
    echo "ERROR: PLACEHOLDER not found in server.env — Step 4a may not have run,"
    echo "ERROR: or DB2 was already configured. Review ${d}{SERVER_ENV} before retrying."
    exit 8
fi

# Patch DB2 fields using same sedstring pattern as generate-configs.sh
# Write to a temp file, then overwrite server.env IN PLACE (not mv) so the
# owner/group/mode/tag set by Step 4a are preserved.
sedstring="s#API_DB_HOST=PLACEHOLDER#API_DB_HOST=${d}{DB2_HOST}#g;"
sedstring="${d}{sedstring} s#API_DB_PORT=PLACEHOLDER#API_DB_PORT=${d}{DB2_PORT}#g;"
sedstring="${d}{sedstring} s#CRYPTO_DB_NAME=PLACEHOLDER#CRYPTO_DB_NAME=${d}{DB2_SUBSYSTEM}#g;"
sedstring="${d}{sedstring} s#API_DB_USER=PLACEHOLDER#API_DB_USER=${d}{DB2_USER}#g;"
sedstring="${d}{sedstring} s#API_DB_PASSWD=PLACEHOLDER#API_DB_PASSWD=${d}{DB2_PASSWORD}#g;"

sed -e "${d}{sedstring}" "${d}{SERVER_ENV}" > "${d}{SERVER_ENV}.new"
if [ ${d}? -ne 0 ]; then
    echo "ERROR: sed failed patching server.env"
    rm -f "${d}{SERVER_ENV}.new"
    exit 8
fi

cat "${d}{SERVER_ENV}.new" > "${d}{SERVER_ENV}"
if [ ${d}? -ne 0 ]; then
    echo "ERROR: Failed to write updated configuration to ${d}{SERVER_ENV}"
    rm -f "${d}{SERVER_ENV}.new"
    exit 8
fi
rm -f "${d}{SERVER_ENV}.new"

echo "DB2 configuration complete"
echo "  server.env updated: ${d}{SERVER_ENV}"
exit 0
