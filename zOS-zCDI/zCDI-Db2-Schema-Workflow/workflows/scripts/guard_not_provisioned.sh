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
# Phase 1e: Not-already-provisioned guard
#
# Reads the object count produced by count-idm-objects.jcl and fails if
# schema CYR_DB2_IDM_SCHEMA already owns tables, views or MQTs.
# This stops a second run from half-failing with "object already exists"
# partway through the SQL chain.
#
# successPattern = "Phase 1 schema guard complete"
# failedPattern  = "SCHEMA-ALREADY-PROVISIONED"
#                  "SCHEMA-GUARD-FAILED"
#--------------------------------------------------------------------

SCHEMA="${instance-CYR_DB2_IDM_SCHEMA}"
SSID="${instance-CYR_DB2_SUBSYSTEM}"
WORKFILE="${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.idmcnt"

cleanup() { rm -f "$WORKFILE"; }
trap cleanup EXIT

echo "=================================================================="
echo " Phase 1e: Not-already-provisioned guard"
echo "   Subsystem : $SSID"
echo "   Schema    : $SCHEMA"
echo "=================================================================="

if [ ! -s "$WORKFILE" ]; then
    echo "SCHEMA-GUARD-FAILED: no query output found. The preceding job step did not produce a result."
    exit 8
fi

if grep -q "SQLCODE" "$WORKFILE" || grep -q "DSNT408I" "$WORKFILE"; then
    echo "SCHEMA-GUARD-FAILED: the catalog query returned an SQL error:"
    cat "$WORKFILE"
    echo "  Check that your user can SELECT from SYSIBM.SYSTABLES."
    exit 8
fi

# DSNTEP2 output format varies by version:
#   Classic : plain numeric line before DSNE610I
#   V13 box : result in a box-drawn table, row "N_|  <count> |"
#             followed by "0SUCCESSFUL RETRIEVAL OF N ROW(S)"
# Try box format first (| ... |), then fall back to classic (DSNE610I).
COUNT=$(awk '
    /\|/ {
        # Extract the last field between | delimiters, strip whitespace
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
        echo "SCHEMA-GUARD-FAILED: could not read the object count from the query output:"
        cat "$WORKFILE"
        exit 8
        ;;
esac

echo "Objects owned by $SCHEMA: $COUNT"

if [ "$COUNT" -gt 0 ]; then
    echo ""
    echo "SCHEMA-ALREADY-PROVISIONED: schema $SCHEMA on $SSID already owns $COUNT table/view/MQT object(s)."
    echo "  Running the SQL members again would fail with 'object already exists'."
    echo "  If this is a completed install, nothing more is needed: continue to Phase 3."
    echo "  If an earlier run failed part-way, clean up the partly created objects before re-running Phase 2."
    exit 8
fi

echo ""
echo "Phase 1 schema guard complete. Schema $SCHEMA is empty on $SSID."
exit 0
