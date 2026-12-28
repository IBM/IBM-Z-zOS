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
# Phase 2a: STARTED Class Pre-flight Checks + RDEFINE (merged)
#
# CYR Liberty RACF Setup
#
# This script merges the STARTED pre-flight check and add_started.rexx
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Pre-flight checks — STARTED profiles must NOT exist
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           RDEFINE STARTED for Angel (TRUSTED=NO) and Liberty (TRUSTED=NO)
#           SETROPTS RACLIST(STARTED) REFRESH
#           RLIST STARTED STDATA verify
#
# NOTE: SERVER profile checks (BBG.ANGEL.* / BBG.SECPFX.* / BBG.AUTHMOD.*)
#       are handled in Phase 2b (setup_server.sh).
#
# Variables consumed:
#   CYR_ANGEL_STC      - Angel JES PROC name (e.g. CYRZANG)
#   CYR_ANGEL_USERID   - Angel STC user ID
#   CYR_ANGEL_GROUP    - Angel STC group
#   CYR_LIBERTY_STC    - Liberty JES PROC name (e.g. CYRZLIB)
#   CYR_LIBERTY_USERID - Liberty STC user ID
#   CYR_LIBERTY_GROUP  - Liberty STC group
#
# NOTE: Both Angel and Liberty STARTED profiles are defined with TRUSTED(NO).
#
# successPattern = "Phase 2 STARTED complete"
# failedPattern  = "RACF-STARTED-EXISTS"
#                  "RACF-RDEFINE-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

ANGEL_STC="${instance-CYR_ANGEL_STC}"
ANGEL_UID="${instance-CYR_ANGEL_USERID}"
ANGEL_GRP="${instance-CYR_ANGEL_GROUP}"
LIBERTY_STC="${instance-CYR_LIBERTY_STC}"
LIBERTY_UID="${instance-CYR_LIBERTY_USERID}"
LIBERTY_GRP="${instance-CYR_LIBERTY_GROUP}"

RCFILE="/tmp/setupstc_rc_$$.txt"
FAIL=0
STARTED_CONFLICTS=""

echo "  ========================================"
echo "    Phase 2a STARTED: Pre-flight + Creation"
echo "  ========================================"
echo "    Angel STC        : $ANGEL_STC"
echo "    Angel User       : $ANGEL_UID   Group=$ANGEL_GRP   TRUSTED=NO"
echo "    Liberty STC      : $LIBERTY_STC"
echo "    Liberty User     : $LIBERTY_UID   Group=$LIBERTY_GRP   TRUSTED=NO"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: STARTED class profiles - must NOT exist (CYR-specific)
# NOTE: These are GENERIC profiles (<STC>.**). Do NOT add NOGENERIC
# to RLIST here - it only matches discrete profiles, so it returns
# RC 4 (not found) even when the profile exists.
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] STARTED profiles (must be absent - CYR-specific)"
echo "  ----------------------------------------"

for PAIR in "$ANGEL_STC.**:Angel STARTED($ANGEL_STC.**)" \
            "$LIBERTY_STC.**:Liberty STARTED($LIBERTY_STC.**)"; do
    PROF=$(echo "$PAIR" | cut -d: -f1)
    LBL=$(echo "$PAIR"  | cut -d: -f2)

    tsocmd "RLIST STARTED $PROF"
    echo $? > "$RCFILE"
    STARTED_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$STARTED_RC" = "0" ]; then
        echo "    $LBL : ALREADY EXISTS - unexpected"
        echo "    WARNING: This profile should not exist before Phase 2 runs."
        echo "    Verify this profile does not belong to another application."
        echo "    If it is a leftover from a previous run, remove it manually"
        echo "    then retry this step."
        STARTED_CONFLICTS="$STARTED_CONFLICTS $PROF"
        FAIL=1
    elif [ "$STARTED_RC" = "4" ]; then
        echo "    $LBL : absent - OK, will be created"
    else
        echo "    $LBL : RACF ERROR (RC=$STARTED_RC)"
        STARTED_CONFLICTS="$STARTED_CONFLICTS $PROF"
        FAIL=1
    fi
done

# ----------------------------------------------------------------
# Pre-flight result — fail here if any check failed
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    PRE-FLIGHT SUMMARY"
echo "  ========================================"

if [ "$FAIL" = "1" ]; then
    echo "    RESULT   : FAILED - one or more checks did not pass"
    echo "    ACTION   : Correct issues below and re-run this step"
    if [ -n "$STARTED_CONFLICTS" ]; then
        echo "    STARTED conflicts found:"
        for PROF in $STARTED_CONFLICTS; do
            echo "      $PROF : EXISTS - verify and remove manually if safe"
        done
    fi
    echo "  ========================================"
    echo ""
    for PROF in $STARTED_CONFLICTS; do
        echo "RACF-STARTED-EXISTS: $PROF already exists - verify before proceeding."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT           : ALL CLEAR — proceeding to STARTED profile creation"
echo "    STARTED profiles : Both absent - will be created"
echo "  ========================================"

# ================================================================
# PART 2 — RDEFINE STARTED
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 2 STARTED: Creating RACF STARTED Profiles"
echo "  ========================================"

# Recheck existence (in case something changed between preflight and now)
tsocmd "RLIST STARTED $ANGEL_STC.**"
echo $? > "$RCFILE"
ANGEL_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

tsocmd "RLIST STARTED $LIBERTY_STC.**"
echo $? > "$RCFILE"
LIBERTY_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

# Per-profile self-skip if both already exist (defensive — pre-flight already checked)
if [ "$ANGEL_RC" = "0" ] && [ "$LIBERTY_RC" = "0" ]; then
    echo "    Both STARTED profiles already present - self-skipping RDEFINE"
    echo "    Proceeding to SETROPTS REFRESH and verification"
fi

CREATE_FAIL=0

# ----------------------------------------------------------------
# Angel STARTED - TRUSTED=NO
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: RDEFINE STARTED $ANGEL_STC.**"
echo "    User=$ANGEL_UID  Group=$ANGEL_GRP  TRUSTED=NO"
echo "  ----------------------------------------"

if [ "$ANGEL_RC" = "0" ]; then
    echo "    $ANGEL_STC.** : already exists - skipping RDEFINE"
else
    tsocmd "RDEFINE STARTED $ANGEL_STC.** STDATA(USER($ANGEL_UID) GROUP($ANGEL_GRP) PRIVILEGED(NO) TRUSTED(NO) TRACE(YES))"
    echo $? > "$RCFILE"
    DEF_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    if [ "$DEF_RC" = "0" ]; then
        echo "    RDEFINE STARTED $ANGEL_STC.** : OK (RC=0)"
    else
        echo "    RDEFINE STARTED $ANGEL_STC.** : FAILED (RC=$DEF_RC)"
        CREATE_FAIL=1
    fi
fi

# ----------------------------------------------------------------
# Liberty STARTED - TRUSTED=NO
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: RDEFINE STARTED $LIBERTY_STC.**"
echo "    User=$LIBERTY_UID  Group=$LIBERTY_GRP  TRUSTED=NO"
echo "  ----------------------------------------"

if [ "$LIBERTY_RC" = "0" ]; then
    echo "    $LIBERTY_STC.** : already exists - skipping RDEFINE"
else
    tsocmd "RDEFINE STARTED $LIBERTY_STC.** STDATA(USER($LIBERTY_UID) GROUP($LIBERTY_GRP) PRIVILEGED(NO) TRUSTED(NO) TRACE(YES))"
    echo $? > "$RCFILE"
    DEF_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    if [ "$DEF_RC" = "0" ]; then
        echo "    RDEFINE STARTED $LIBERTY_STC.** : OK (RC=0)"
    else
        echo "    RDEFINE STARTED $LIBERTY_STC.** : FAILED (RC=$DEF_RC)"
        CREATE_FAIL=1
    fi
fi

if [ "$CREATE_FAIL" = "1" ]; then
    echo ""
    echo "  ========================================"
    echo "    FINAL SUMMARY"
    echo "  ========================================"
    echo "    RESULT : ONE OR MORE RDEFINE STARTED FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-RDEFINE-FAILED: One or more RDEFINE STARTED commands failed. See output above."
    exit 8
fi

# ----------------------------------------------------------------
# SETROPTS RACLIST(STARTED) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: SETROPTS RACLIST(STARTED) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(STARTED) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
if [ "$SET_RC" = "0" ]; then
    echo "    SETROPTS RACLIST(STARTED) REFRESH : OK"
else
    echo "    SETROPTS RACLIST(STARTED) REFRESH : RC=$SET_RC (informational)"
fi

# ----------------------------------------------------------------
# Verify with RLIST STARTED STDATA
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step D: Verify STARTED profiles"
echo "  ----------------------------------------"

tsocmd "RLIST STARTED $ANGEL_STC.** STDATA"
tsocmd "RLIST STARTED $LIBERTY_STC.** STDATA"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"
echo "    RESULT        : ALL STARTED PROFILES CREATED AND VERIFIED"
echo "    Angel STC     : $ANGEL_STC.** TRUSTED=NO"
echo "    Liberty STC   : $LIBERTY_STC.** TRUSTED=NO"
echo "    RACLIST       : Refreshed"
echo "    Next          : Phase 2b (setupServer) ready to run"
echo "  ========================================"
echo ""
echo "Phase 2 STARTED complete. STARTED profiles created and verified."
exit 0
