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
#--------------------------------------------------------------------
# Phase 3b: Post-provisioning schema verification
#
# Reads the object count produced by count-idm-objects.jcl and fails
# if schema CYR_DB2_IDM_SCHEMA owns no tables, views or MQTs after the
# SQL chain has finished.
#
# successPattern = "Phase 3 schema verification complete"
# failedPattern  = "SCHEMA-VERIFY-FAILED"
#--------------------------------------------------------------------

SCHEMA="${instance-CYR_DB2_IDM_SCHEMA}"
SSID="${instance-CYR_DB2_SUBSYSTEM}"
WORKFILE="${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.idmcnt"

cleanup() { rm -f "$WORKFILE"; }
trap cleanup EXIT

echo "=================================================================="
echo " Phase 3b: Post-provisioning schema verification"
echo "   Subsystem : $SSID"
echo "   Schema    : $SCHEMA"
echo "=================================================================="

if [ ! -s "$WORKFILE" ]; then
    echo "SCHEMA-VERIFY-FAILED: no query output found. The preceding job step did not produce a result."
    exit 8
fi

if grep -q "SQLCODE" "$WORKFILE" || grep -q "DSNT408I" "$WORKFILE"; then
    echo "SCHEMA-VERIFY-FAILED: the catalog query returned an SQL error:"
    cat "$WORKFILE"
    exit 8
fi

# DSNTEP2 output format varies by version:
#   Classic : plain numeric line before DSNE610I
#   V13 box : result in a box-drawn table, row "N_|  <count> |"
#             followed by "0SUCCESSFUL RETRIEVAL OF N ROW(S)"
# Try box format first (| ... |), then fall back to classic (DSNE610I).
COUNT=$(awk '
    /\|/ {
        n = split($0, a, "|")
        for (i = n; i >= 1; i--) {
            gsub(/^[ \t]+|[ \t]+$/, "", a[i])
            if (a[i] ~ /^[0-9]+$/) { last = a[i]; break }
        }
    }
    /SUCCESSFUL RETRIEVAL/ { if (last != "") { print last; exit } }
    /DSNE610I/             { if (last != "") { print last; exit } }
    /^[^A-Za-z]*[0-9]+ *$/ { last = $NF }
' "$WORKFILE")

case "$COUNT" in
    ''|*[!0-9]*)
        echo "SCHEMA-VERIFY-FAILED: could not read the object count from the query output:"
        cat "$WORKFILE"
        exit 8
        ;;
esac

echo "Objects owned by $SCHEMA: $COUNT (tables, views and MQTs)"

if [ "$COUNT" -eq 0 ]; then
    echo ""
    echo "SCHEMA-VERIFY-FAILED: schema $SCHEMA owns no objects on $SSID."
    echo "  Phase 2 jobs finished but created nothing under this schema."
    echo "  Check that CYR_DB2_IDM_SCHEMA matches the schema used inside the SQL members."
    exit 8
fi

echo ""
echo "Phase 3 schema verification complete. $COUNT object(s) found under $SCHEMA."
exit 0
