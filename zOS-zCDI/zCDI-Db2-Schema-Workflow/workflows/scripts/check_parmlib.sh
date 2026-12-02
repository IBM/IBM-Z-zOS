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
# Phase 1c: Library and SQL member pre-flight
#
# Read-only. Verifies, before any SQL is executed:
#   [1] Db2 load library  HLQ.SDSNLOAD            exists
#   [2] Db2 RUNLIB        CYR_DB2_RUNLIB          exists and contains DSNTEP2
#   [3] SQL library       CYR_SQL_PDS             exists and is partitioned
#   [4] The 8 mandatory SQL members are present
#
# Every problem is reported in one run, then the step fails if any
# mandatory check failed.
#
# successPattern = "Phase 1 library check complete"
# failedPattern  = "LIBRARY-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

SDSNLOAD="${instance-CYR_DB2_HLQ}.SDSNLOAD"
RUNLIB="${instance-CYR_DB2_RUNLIB}"
PDS="${instance-CYR_SQL_PDS}"
MANDATORY="CYRIDMIN CYRIDMDT CYRCFGIN CYRCFGDT CYRPROCS CYRIDMVW CYRSTGIN CYRSTGDT"
FAIL=0

echo "=================================================================="
echo " Phase 1c: Library and SQL member pre-flight"
echo "   Load library : $SDSNLOAD"
echo "   RUNLIB       : $RUNLIB"
echo "   SQL library  : $PDS"
echo "=================================================================="

# list_members <dsn> : prints LISTDS MEMBERS output, returns the LISTDS RC
list_members() {
    tsocmd "LISTDS '$1' MEMBERS" 2>&1
}

echo ""
echo "--- [1] Db2 load library ---"
OUT=$(list_members "$SDSNLOAD"); RC=$?
if [ "$RC" = "0" ]; then
    echo "PASSED  $SDSNLOAD exists"
else
    echo "FAILED  $SDSNLOAD not found or not accessible (RC=$RC)"
    echo "        Check CYR_DB2_HLQ. It must not end with a dot."
    FAIL=1
fi

echo ""
echo "--- [2] Db2 RUNLIB ---"
OUT=$(list_members "$RUNLIB"); RC=$?
if [ "$RC" != "0" ]; then
    echo "FAILED  $RUNLIB not found or not accessible (RC=$RC)"
    echo "        Check CYR_DB2_RUNLIB."
    FAIL=1
elif echo "$OUT" | sed 's/^ *//;s/ *$//' | grep -qx "DSNTEP2"; then
    echo "PASSED  $RUNLIB exists and contains DSNTEP2"
else
    echo "FAILED  $RUNLIB exists but member DSNTEP2 was not found"
    FAIL=1
fi

echo ""
echo "--- [3] SQL library ---"
OUT=$(list_members "$PDS"); RC=$?
PDS_OK=0
if [ "$RC" != "0" ]; then
    echo "FAILED  $PDS not found or not accessible (RC=$RC)"
    echo "        Check CYR_SQL_PDS and that your user has READ access."
    FAIL=1
elif echo "$OUT" | grep -q "MEMBERS--"; then
    echo "PASSED  $PDS exists and is a partitioned dataset"
    PDS_OK=1
else
    echo "FAILED  $PDS exists but is not a partitioned dataset (no member list)"
    FAIL=1
fi

echo ""
echo "--- [4] Mandatory SQL members (execution order) ---"
if [ "$PDS_OK" = "1" ]; then
    MEMBERS=$(echo "$OUT" | sed 's/^ *//;s/ *$//')
    for MBR in $MANDATORY; do
        if echo "$MEMBERS" | grep -qx "$MBR"; then
            echo "PASSED  $MBR"
        else
            echo "FAILED  $MBR is missing from $PDS"
            FAIL=1
        fi
    done
else
    echo "SKIPPED member checks because the SQL library check failed"
fi

echo ""
echo "=================================================================="
if [ "$FAIL" = "1" ]; then
    echo " RESULT: ONE OR MORE MANDATORY CHECKS FAILED"
    echo " ACTION: Fix the FAILED items above (upload missing members from the"
    echo "         zCDI product SAMPLIB to $PDS) and re-run this step."
    echo "=================================================================="
    echo "LIBRARY-PREFLIGHT-FAILED: see FAILED lines above."
    exit 8
fi
echo " RESULT: ALL MANDATORY CHECKS PASSED"
echo "=================================================================="
echo "Phase 1 library check complete. All libraries and SQL members verified."
exit 0
