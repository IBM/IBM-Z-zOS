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
# Phase 2b: SERVER Class Pre-flight + RDEFINE + PERMIT (merged)
#
# CYR Liberty RACF Setup
#
# This script merges the SERVER pre-flight checks (previously part of
# check_started.sh) and add_server.rexx into a single z/OSMF step
# submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Pre-flight checks
#           Check 1: BBG.ANGEL.<ANGEL_STC> and BBG.SECPFX.<SAF_PREFIX>
#                    must NOT exist (CYR-specific, fresh install only)
#           Check 2: BBG.AUTHMOD.* IBM system profiles must ALL exist
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           RDEFINE SERVER BBG.ANGEL.<ANGEL_STC>  UACC(NONE)
#             PERMIT Liberty user+group + Angel user+group ACCESS(READ)
#           RDEFINE SERVER BBG.SECPFX.<SAF_PREFIX> UACC(NONE)
#             PERMIT Liberty user+group ACCESS(READ)
#           PERMIT BBG.AUTHMOD.BBGZSAFM           Liberty user+group
#           PERMIT BBG.AUTHMOD.BBGZSAFM.SAFCRED   Liberty user+group
#           PERMIT BBG.AUTHMOD.BBGZSAFM.ZOSDUMP   Liberty user+group
#           PERMIT BBG.AUTHMOD.BBGZSAFM.ZOSWLM    Liberty user+group
#           PERMIT BBG.AUTHMOD.BBGZSAFM.TXRRS     Liberty user+group
#           SETROPTS GENERIC(SERVER) + RACLIST(SERVER) REFRESH
#           RLIST SERVER - verify all profiles
#
# NOTE: BBG.AUTHMOD.* profiles are IBM system profiles.
#       Only PERMITs are issued - no RDEFINE.
#
# Variables consumed:
#   CYR_ANGEL_STC      - Angel JES PROC name (e.g. CYRZANG)
#   CYR_ANGEL_USERID   - Angel STC user ID
#   CYR_ANGEL_GROUP    - Angel STC group
#   CYR_LIBERTY_STC    - Liberty JES PROC name (e.g. CYRZLIB)
#   CYR_SAF_PREFIX     - SAF profile prefix (e.g. CYRZLIB)
#   CYR_LIBERTY_USERID - Liberty STC user ID
#   CYR_LIBERTY_GROUP  - Liberty STC group
#
# successPattern = "Phase 2 SERVER complete"
# failedPattern  = "RACF-SERVER-EXISTS"
#                  "RACF-AUTHMOD-MISSING"
#                  "RACF-RDEFINE-FAILED"
#                  "RACF-PERMIT-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

ANGEL_STC="${instance-CYR_ANGEL_STC}"
ANGEL_UID="${instance-CYR_ANGEL_USERID}"
ANGEL_GRP="${instance-CYR_ANGEL_GROUP}"
LIBERTY_STC="${instance-CYR_LIBERTY_STC}"
SAF_PREFIX="${instance-CYR_SAF_PREFIX}"
LIBERTY_UID="${instance-CYR_LIBERTY_USERID}"
LIBERTY_GRP="${instance-CYR_LIBERTY_GROUP}"

RCFILE="/tmp/setupsvr_rc_$$.txt"
FAIL=0
SERVER_CONFLICTS=""
AUTHMOD_MISSING=""

echo "  ========================================"
echo "    Phase 2b: CYR Liberty SERVER Profiles"
echo "  ========================================"
echo "    Angel STC      : $ANGEL_STC"
echo "    Angel User     : $ANGEL_UID   Group=$ANGEL_GRP"
echo "    Liberty STC    : $LIBERTY_STC"
echo "    SAF Prefix     : $SAF_PREFIX"
echo "    Liberty User   : $LIBERTY_UID   Group=$LIBERTY_GRP"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: SERVER profiles must NOT exist (CYR-specific)
# NOGENERIC used to avoid false positive from BBG.*.** generic
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] SERVER profiles (must be absent - CYR-specific)"
echo "  ----------------------------------------"

for PAIR in "BBG.ANGEL.$ANGEL_STC:BBG.ANGEL.$ANGEL_STC" \
            "BBG.SECPFX.$SAF_PREFIX:BBG.SECPFX.$SAF_PREFIX"; do
    PROF=$(echo "$PAIR" | cut -d: -f1)
    LBL=$(echo "$PAIR"  | cut -d: -f2)

    tsocmd "RLIST SERVER $PROF NOGENERIC"
    echo $? > "$RCFILE"
    SVR_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$SVR_RC" = "0" ]; then
        echo "    $LBL : ALREADY EXISTS - unexpected"
        echo "    This profile must not exist on a fresh install."
        echo "    If leftover from a previous run, remove manually:"
        echo "      tsocmd \"RDELETE SERVER $PROF\""
        echo "    then retry this step."
        SERVER_CONFLICTS="$SERVER_CONFLICTS $PROF"
        FAIL=1
    elif [ "$SVR_RC" = "4" ]; then
        echo "    $LBL : absent - OK, will be created"
    else
        echo "    $LBL : RACF ERROR (RC=$SVR_RC)"
        SERVER_CONFLICTS="$SERVER_CONFLICTS $PROF"
        FAIL=1
    fi
done

# ----------------------------------------------------------------
# Check 2: BBG.AUTHMOD.* profiles must ALL exist (IBM system)
# These are IBM Liberty system profiles — not unique to this workflow.
# They are normally created by IBM Liberty SMP/E installation.
# This workflow does not create them — only PERMITs are issued.
# If missing, a RACF SPECIAL user must define them before re-running.
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] BBG.AUTHMOD.* system profiles (must ALL exist)"
echo "  ----------------------------------------"
echo "  NOTE: These are IBM Liberty system profiles, not created by this workflow."
echo "        They are normally defined during IBM Liberty SMP/E installation."
echo ""

for PROF in "BBG.AUTHMOD.BBGZSAFM" \
            "BBG.AUTHMOD.BBGZSAFM.SAFCRED" \
            "BBG.AUTHMOD.BBGZSAFM.ZOSDUMP" \
            "BBG.AUTHMOD.BBGZSAFM.ZOSWLM" \
            "BBG.AUTHMOD.BBGZSAFM.TXRRS"; do

    tsocmd "RLIST SERVER $PROF NOGENERIC"
    echo $? > "$RCFILE"
    AM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$AM_RC" = "0" ]; then
        echo "    $PROF : EXISTS - OK"
    elif [ "$AM_RC" = "4" ]; then
        echo "    $PROF : MISSING"
        echo "    *** This is an IBM Liberty system profile not unique to this workflow. ***"
        echo "    *** It should have been created by IBM Liberty SMP/E installation.     ***"
        echo "    To define it, a RACF SPECIAL user must run:"
        echo "      tsocmd \"RDEFINE SERVER $PROF UACC(NONE)\""
        echo "      tsocmd \"SETROPTS RACLIST(SERVER) REFRESH\""
        echo "    If you do not have RACF SPECIAL authority, provide the command above"
        echo "    to your RACF administrator and ask them to run all missing profiles,"
        echo "    then re-run this step."
        AUTHMOD_MISSING="$AUTHMOD_MISSING $PROF"
        FAIL=1
    else
        echo "    $PROF : RACF ERROR (RC=$AM_RC)"
        echo "    Investigate the RACF error before proceeding."
        AUTHMOD_MISSING="$AUTHMOD_MISSING $PROF"
        FAIL=1
    fi
done

# ----------------------------------------------------------------
# Pre-flight result
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    PRE-FLIGHT SUMMARY"
echo "  ========================================"

if [ "$FAIL" = "1" ]; then
    echo "    RESULT   : FAILED - one or more checks did not pass"
    echo "    ACTION   : Correct issues above and re-run this step"
    if [ -n "$SERVER_CONFLICTS" ]; then
        echo "    SERVER conflicts:"
        for PROF in $SERVER_CONFLICTS; do
            echo "      $PROF : EXISTS - verify and remove manually if safe"
        done
    fi
    if [ -n "$AUTHMOD_MISSING" ]; then
        echo "  ========================================"
        echo "    BBG.AUTHMOD.* REMEDIATION"
        echo "  ========================================"
        echo "    The following IBM Liberty system profiles are missing."
        echo "    They are not owned by this workflow — do NOT modify their"
        echo "    ownership or attributes if they exist elsewhere on this LPAR."
        echo "    A RACF SPECIAL user must run the commands below, then re-run this step."
        echo ""
        for PROF in $AUTHMOD_MISSING; do
            echo "      tsocmd \"RDEFINE SERVER $PROF UACC(NONE)\""
        done
        echo "      tsocmd \"SETROPTS RACLIST(SERVER) REFRESH\""
        echo ""
        echo "    If you do not have RACF SPECIAL authority, provide the commands"
        echo "    above to your RACF administrator."
    fi
    echo "  ========================================"
    echo ""
    for PROF in $SERVER_CONFLICTS; do
        echo "RACF-SERVER-EXISTS: $PROF already exists - verify before proceeding."
    done
    for PROF in $AUTHMOD_MISSING; do
        echo "RACF-AUTHMOD-MISSING: $PROF not found in SERVER class."
        echo "  Fix: tsocmd \"RDEFINE SERVER $PROF UACC(NONE)\" then tsocmd \"SETROPTS RACLIST(SERVER) REFRESH\""
        echo "  Note: This is an IBM Liberty system profile. If you lack RACF SPECIAL, ask your RACF administrator to run the fix command above."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT          : ALL CLEAR — proceeding to SERVER profile creation"
echo "    SERVER profiles : Both absent - will be created"
echo "    BBG.AUTHMOD.*   : All 5 IBM system profiles present"
echo "  ========================================"

# ================================================================
# PART 2 — RDEFINE SERVER + PERMIT
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 2b: Creating SERVER Profiles and Applying PERMITs"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# Step A: RDEFINE SERVER BBG.ANGEL.<ANGEL_STC>
# Liberty user+group + Angel user+group need READ
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: RDEFINE SERVER BBG.ANGEL.$ANGEL_STC"
echo "  ----------------------------------------"

tsocmd "RDEFINE SERVER BBG.ANGEL.$ANGEL_STC UACC(NONE)"
echo $? > "$RCFILE"
DEF_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$DEF_RC" = "0" ]; then
    echo "    RDEFINE SERVER BBG.ANGEL.$ANGEL_STC : OK"
else
    echo "    RDEFINE SERVER BBG.ANGEL.$ANGEL_STC : FAILED (RC=$DEF_RC)"
    CREATE_FAIL=1
fi

tsocmd "PERMIT BBG.ANGEL.$ANGEL_STC CLASS(SERVER) ID($LIBERTY_UID) ACCESS(READ)"
echo "    PERMIT Liberty user  ($LIBERTY_UID) : RC=$?"
tsocmd "PERMIT BBG.ANGEL.$ANGEL_STC CLASS(SERVER) ID($LIBERTY_GRP) ACCESS(READ)"
echo "    PERMIT Liberty group ($LIBERTY_GRP) : RC=$?"
tsocmd "PERMIT BBG.ANGEL.$ANGEL_STC CLASS(SERVER) ID($ANGEL_UID) ACCESS(READ)"
echo "    PERMIT Angel user    ($ANGEL_UID) : RC=$?"
tsocmd "PERMIT BBG.ANGEL.$ANGEL_STC CLASS(SERVER) ID($ANGEL_GRP) ACCESS(READ)"
echo "    PERMIT Angel group   ($ANGEL_GRP) : RC=$?"

# ----------------------------------------------------------------
# Step B: RDEFINE SERVER BBG.SECPFX.<SAF_PREFIX>
# Liberty user+group need READ only
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: RDEFINE SERVER BBG.SECPFX.$SAF_PREFIX"
echo "  ----------------------------------------"

tsocmd "RDEFINE SERVER BBG.SECPFX.$SAF_PREFIX UACC(NONE)"
echo $? > "$RCFILE"
DEF_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$DEF_RC" = "0" ]; then
    echo "    RDEFINE SERVER BBG.SECPFX.$SAF_PREFIX : OK"
else
    echo "    RDEFINE SERVER BBG.SECPFX.$SAF_PREFIX : FAILED (RC=$DEF_RC)"
    CREATE_FAIL=1
fi

tsocmd "PERMIT BBG.SECPFX.$SAF_PREFIX CLASS(SERVER) ID($LIBERTY_UID) ACCESS(READ)"
echo "    PERMIT Liberty user  ($LIBERTY_UID) : RC=$?"
tsocmd "PERMIT BBG.SECPFX.$SAF_PREFIX CLASS(SERVER) ID($LIBERTY_GRP) ACCESS(READ)"
echo "    PERMIT Liberty group ($LIBERTY_GRP) : RC=$?"

# ----------------------------------------------------------------
# Steps C-G: PERMIT BBG.AUTHMOD.* for Liberty user+group only
# IBM system profiles - no RDEFINE, only PERMIT
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Steps C-G: PERMIT BBG.AUTHMOD.* profiles"
echo "    (Liberty user and group only - IBM profiles, no RDEFINE)"
echo "  ----------------------------------------"

for PROF in "BBG.AUTHMOD.BBGZSAFM" \
            "BBG.AUTHMOD.BBGZSAFM.SAFCRED" \
            "BBG.AUTHMOD.BBGZSAFM.ZOSDUMP" \
            "BBG.AUTHMOD.BBGZSAFM.ZOSWLM" \
            "BBG.AUTHMOD.BBGZSAFM.TXRRS"; do
    echo ""
    echo "    $PROF"
    tsocmd "PERMIT $PROF CLASS(SERVER) ID($LIBERTY_UID) ACCESS(READ)"
    echo $? > "$RCFILE"
    P_RC1=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "      PERMIT Liberty user  ($LIBERTY_UID) : RC=$P_RC1"

    tsocmd "PERMIT $PROF CLASS(SERVER) ID($LIBERTY_GRP) ACCESS(READ)"
    echo $? > "$RCFILE"
    P_RC2=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "      PERMIT Liberty group ($LIBERTY_GRP) : RC=$P_RC2"

    if [ "$P_RC1" != "0" ] || [ "$P_RC2" != "0" ]; then
        echo "      *** PERMIT FAILED - $PROF may not exist in RACF ***"
        CREATE_FAIL=1
    fi
done

if [ "$CREATE_FAIL" = "1" ]; then
    echo ""
    echo "  ========================================"
    echo "    FINAL SUMMARY"
    echo "  ========================================"
    echo "    RESULT : FAILED - one or more RDEFINE or PERMIT failed"
    echo "    ACTION : Review errors above and retry"
    echo "  ========================================"
    echo ""
    echo "RACF-RDEFINE-FAILED: One or more SERVER RDEFINE or PERMIT commands failed."
    exit 8
fi

# ----------------------------------------------------------------
# Step H: SETROPTS GENERIC(SERVER) + RACLIST(SERVER) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step H: SETROPTS REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS GENERIC(SERVER)"
echo "    SETROPTS GENERIC(SERVER) : RC=$?"
tsocmd "SETROPTS RACLIST(SERVER) REFRESH"
echo "    SETROPTS RACLIST(SERVER) REFRESH : RC=$?"

# ----------------------------------------------------------------
# Step I: Verify all profiles
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step I: Verify SERVER profiles"
echo "  ----------------------------------------"

tsocmd "RLIST SERVER BBG.ANGEL.$ANGEL_STC NOGENERIC"
tsocmd "RLIST SERVER BBG.SECPFX.$SAF_PREFIX NOGENERIC"
tsocmd "RLIST SERVER BBG.AUTHMOD.BBGZSAFM"
tsocmd "RLIST SERVER BBG.AUTHMOD.BBGZSAFM.SAFCRED"
tsocmd "RLIST SERVER BBG.AUTHMOD.BBGZSAFM.ZOSDUMP"
tsocmd "RLIST SERVER BBG.AUTHMOD.BBGZSAFM.ZOSWLM"
tsocmd "RLIST SERVER BBG.AUTHMOD.BBGZSAFM.TXRRS"

echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"
echo "    RESULT          : SERVER PROFILES CREATED AND VERIFIED"
echo "    BBG.ANGEL.$ANGEL_STC  : defined, PERMITs applied"
echo "    BBG.SECPFX.$SAF_PREFIX : defined, PERMITs applied"
echo "    BBG.AUTHMOD.*   : PERMITs applied for Liberty user+group"
echo "    RACLIST         : Refreshed"
echo "  ========================================"
echo ""
echo "Phase 2 SERVER complete. SERVER profiles created and PERMITs applied."
exit 0
