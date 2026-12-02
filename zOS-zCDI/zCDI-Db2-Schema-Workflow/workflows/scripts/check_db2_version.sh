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
# Phase 1b: Db2 version gate
#
# Parses the -DISPLAY GROUP output captured by Phase 1a and fails
# unless subsystem CYR_DB2_SUBSYSTEM is ACTIVE at Db2 V13 or higher.
# The work file is always deleted before the script exits.
#
# Exit codes: 0 = pass, 8 = fail (step goes to Failed)
# Submitted as shell-JCL. Do not use brace variable syntax in this
# file: the workflow engine would treat it as a workflow variable.
#--------------------------------------------------------------------

SSID="${instance-CYR_DB2_SUBSYSTEM}"
WORKFILE="${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.db2grp"
MIN_MAJOR=13

cleanup() { rm -f "$WORKFILE"; }
trap cleanup EXIT

echo "=================================================================="
echo " Phase 1b: Db2 subsystem version check"
echo " Subsystem : $SSID"
echo " Minimum   : Db2 V$MIN_MAJOR"
echo "=================================================================="

if [ ! -s "$WORKFILE" ]; then
    echo "DB2-VERSION-CHECK-FAILED: no -DISPLAY GROUP output found."
    echo "  Phase 1a must complete with RC=0 first. Check its SYSTSPRT and SYSPRINT in SDSF."
    exit 8
fi

echo "--- -DISPLAY GROUP output ---"
cat "$WORKFILE"
echo "-----------------------------"

# The member row has the form: <member> <id> <ssid> <cmdprefix> ACTIVE <lvl> ...
# LVL is a 3-digit code: 131 = V13R1, 121 = V12R1. The first two digits are the version.
ROW=$(grep " $SSID " "$WORKFILE" | grep " ACTIVE " | head -n 1)

if [ -z "$ROW" ]; then
    echo "DB2-NOT-ACTIVE: no ACTIVE member row found for subsystem $SSID."
    echo "  Confirm the subsystem is started:  /D A,$SSID  (or -DISPLAY GROUP from a Db2 console)"
    echo "  Confirm CYR_DB2_SUBSYSTEM and the SDSNLOAD library are correct."
    exit 8
fi

LVL=$(echo "$ROW" | awk '{ for (i = 1; i < NF; i++) if ($i == "ACTIVE") { print $(i + 1); exit } }')

case "$LVL" in
    [0-9][0-9][0-9]*)  ;;
    *)
        echo "DB2-VERSION-CHECK-FAILED: could not read a numeric LVL value after ACTIVE (got '$LVL')."
        echo "  Row examined: $ROW"
        exit 8
        ;;
esac

MAJOR=$(echo "$LVL" | cut -c1-2)
echo "Detected LVL=$LVL (Db2 V$MAJOR)"

if [ "$MAJOR" -ge "$MIN_MAJOR" ]; then
    echo ""
    echo "Phase 1 Db2 version check complete. Db2 V$MAJOR meets the V$MIN_MAJOR minimum."
    exit 0
fi

echo "DB2-VERSION-TOO-LOW: Db2 V$MAJOR is below the required V$MIN_MAJOR. Upgrade Db2 before provisioning."
exit 8
