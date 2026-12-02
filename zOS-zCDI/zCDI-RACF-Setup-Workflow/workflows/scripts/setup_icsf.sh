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
# Phase 5a/5b: ICSF Pre-flight Checks + CSFSERV Permits (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 5a (check_icsf.sh) and Phase 5b (add_icsf.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Storage mode gate (same logic as check_icsf.sh)
#           If SOFTWARE -> print "not required", exit 0 immediately
#           If HARDWARE -> run remaining pre-flight checks:
#             Check CSFSERV profiles exist, Angel/Liberty users exist,
#             Angel/Liberty groups exist.
#           If ANY check fails -> print ICSF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached for HARDWARE with all checks passing
#           PERMIT CSFRNGL for all 4 IDs (Liberty+Angel user and group)
#           PERMIT CSFOWH/CSFPKI/CSFIQF/CSFPKG for Liberty user+group only
#           SETROPTS RACLIST(CSFSERV) REFRESH
#
# Variables consumed:
#   CYR_KEY_STORAGE     - SOFTWARE or HARDWARE
#   CYR_ANGEL_USERID    - Angel user ID
#   CYR_LIBERTY_USERID  - Liberty user ID
#   CYR_ANGEL_GROUP     - Angel group
#   CYR_LIBERTY_GROUP   - Liberty group
#
# NOTE: This workflow never creates CSFSERV profiles.
#       Only PERMITs are added to existing IBM-supplied profiles.
#
# successPattern = "Phase 5 ICSF complete"
# failedPattern  = "ICSF-PROFILE-NOT-FOUND"
#                  "ICSF-USER-NOT-FOUND"
#                  "ICSF-GROUP-NOT-FOUND"
#                  "ICSF-PERMIT-FAILED"
#                  "ICSF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

STORAGE="${instance-CYR_KEY_STORAGE}"
ANGEL_USER="${instance-CYR_ANGEL_USERID}"
LIBERTY_USER="${instance-CYR_LIBERTY_USERID}"
ANGEL_GROUP="${instance-CYR_ANGEL_GROUP}"
LIBERTY_GROUP="${instance-CYR_LIBERTY_GROUP}"

RCFILE="/tmp/setupicsf_rc_$$.txt"
SCANFILE="/tmp/setupicsf_scan_$$.txt"
FAIL=0
MISSING_PROFILES=""
MISSING_USERS=""
MISSING_GROUPS=""

echo "  ========================================"
echo "    Phase 5 ICSF: Pre-flight + CSFSERV Permits"
echo "  ========================================"
echo "    Storage Mode   : $STORAGE"
echo "    Angel User     : $ANGEL_USER"
echo "    Liberty User   : $LIBERTY_USER"
echo "    Angel Group    : $ANGEL_GROUP"
echo "    Liberty Group  : $LIBERTY_GROUP"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: Storage mode gate
# SOFTWARE -> ICSF permits not required, exit 0 immediately
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Storage mode gating"
echo "  ----------------------------------------"

if [ "$STORAGE" = "SOFTWARE" ]; then
    echo "    Storage mode   : SOFTWARE"
    echo "    ICSF permits   : NOT REQUIRED"
    echo "    Reason         : Private key stored in RACF - no ICSF PKDS access needed"
    echo ""
    echo "  ========================================"
    echo "    FINAL SUMMARY"
    echo "  ========================================"
    echo "    RESULT         : NOT REQUIRED"
    echo "    Storage Mode   : SOFTWARE - no ICSF permits needed"
    echo "  ========================================"
    echo ""
    echo "Phase 5 ICSF complete. ICSF permits not required for SOFTWARE mode."
    exit 0
fi

echo "    Storage mode   : $STORAGE"
echo "    ICSF permits   : REQUIRED - proceeding with checks"

# ----------------------------------------------------------------
# Check 2: Required CSFSERV profiles must exist
# One SEARCH scan - reuse output for all profile checks
# These are IBM ICSF system profiles — not unique to this workflow.
# This workflow does not create them — only PERMITs are issued.
# If missing, the ICSF or RACF administrator must define them before re-running.
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] Required CSFSERV profiles must exist"
echo "  ----------------------------------------"
echo "  NOTE: These are IBM ICSF system profiles, not created by this workflow."
echo "        They are normally defined by the ICSF administrator on this LPAR."
echo "  Running: SEARCH CLASS(CSFSERV)"
echo ""

tsocmd "SEARCH CLASS(CSFSERV)" > "$SCANFILE" 2>&1
echo $? > "$RCFILE"
SEARCH_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

cat "$SCANFILE"
echo ""

if [ "$SEARCH_RC" != "0" ]; then
    echo "    SEARCH CLASS(CSFSERV) : RACF ERROR (RC=$SEARCH_RC)"
    echo "    Cannot verify CSFSERV profiles — SEARCH CLASS(CSFSERV) failed (RC=$SEARCH_RC)."
    echo "    Ensure CSFSERV class is active: tsocmd \"SETROPTS CLASSACT(CSFSERV)\""
    echo "    Then contact your ICSF or RACF administrator to verify profiles exist."
    MISSING_PROFILES="SEARCH_FAILED"
    FAIL=1
else
    PROFILES="CSFRNGL CSFOWH CSFPKI CSFIQF CSFPKG CSFDSV CSFDSG CSFPKX"
    for PROF in $PROFILES; do
        if grep -q "^$PROF" "$SCANFILE" 2>/dev/null; then
            echo "    CSFSERV($PROF) : FOUND - OK"
        else
            echo "    CSFSERV($PROF) : NOT FOUND - FAIL"
            echo "    *** This is an IBM ICSF system profile not unique to this workflow. ***"
            echo "    To define it, a RACF SPECIAL user must run:"
            echo "      tsocmd \"RDEFINE CSFSERV $PROF UACC(NONE)\""
            echo "      tsocmd \"SETROPTS RACLIST(CSFSERV) REFRESH\""
            echo "    If you do not have RACF SPECIAL authority, provide the command above"
            echo "    to your ICSF or RACF administrator, then re-run this step."
            MISSING_PROFILES="$MISSING_PROFILES $PROF"
            FAIL=1
        fi
    done
fi

rm -f "$SCANFILE"

# ----------------------------------------------------------------
# Check 3: Angel and Liberty user IDs must exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] Angel and Liberty user IDs must exist"
echo "  ----------------------------------------"

for CHKUSER in "$ANGEL_USER" "$LIBERTY_USER"; do
    echo ""
    tsocmd "LISTUSER $CHKUSER"
    echo $? > "$RCFILE"
    USR_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$USR_RC" = "0" ]; then
        echo "    $CHKUSER : FOUND - OK"
    elif [ "$USR_RC" = "4" ]; then
        echo "    $CHKUSER : NOT FOUND - FAIL"
        echo "      Action: Phase 1 Users must complete successfully before Phase 5."
        MISSING_USERS="$MISSING_USERS $CHKUSER"
        FAIL=1
    else
        echo "    $CHKUSER : RACF ERROR (RC=$USR_RC) - FAIL"
        MISSING_USERS="$MISSING_USERS $CHKUSER"
        FAIL=1
    fi
done

# ----------------------------------------------------------------
# Check 4: Angel and Liberty groups must exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 4] Angel and Liberty groups must exist"
echo "  ----------------------------------------"
echo "  Note: PERMITs will be applied to both user IDs and their groups"
echo ""

for CHKGRP in "$ANGEL_GROUP" "$LIBERTY_GROUP"; do
    echo ""
    tsocmd "LISTGRP $CHKGRP OMVS"
    echo $? > "$RCFILE"
    GRP_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$GRP_RC" = "0" ]; then
        echo "    $CHKGRP : FOUND - OK"
    elif [ "$GRP_RC" = "4" ]; then
        echo "    $CHKGRP : NOT FOUND - FAIL"
        echo "      Action: Phase 1a must complete successfully before Phase 5."
        MISSING_GROUPS="$MISSING_GROUPS $CHKGRP"
        FAIL=1
    else
        echo "    $CHKGRP : RACF ERROR (RC=$GRP_RC) - FAIL"
        MISSING_GROUPS="$MISSING_GROUPS $CHKGRP"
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
    echo "    ACTION   : Fix all issues below before re-running this step"
    echo "  ========================================"
    echo ""
    for PROF in $MISSING_PROFILES; do
        echo "ICSF-PROFILE-NOT-FOUND: CSFSERV profile '$PROF' not found."
        echo "  Fix: tsocmd \"RDEFINE CSFSERV $PROF UACC(NONE)\" then tsocmd \"SETROPTS RACLIST(CSFSERV) REFRESH\""
        echo "  Note: IBM ICSF system profile. If you lack RACF SPECIAL, ask your ICSF or RACF administrator."
    done
    for CHKUSER in $MISSING_USERS; do
        echo "ICSF-USER-NOT-FOUND: User '$CHKUSER' not found - Phase 1 Users must complete first."
    done
    for CHKGRP in $MISSING_GROUPS; do
        echo "ICSF-GROUP-NOT-FOUND: Group '$CHKGRP' not found - Phase 1a must complete first."
    done
    echo "ICSF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT           : ALL CLEAR — proceeding to CSFSERV permits"
echo "    Storage Mode     : $STORAGE - ICSF permits required"
echo "    CSFSERV Profiles : all 5 profiles present"
echo "    Users            : $ANGEL_USER and $LIBERTY_USER present"
echo "    Groups           : $ANGEL_GROUP and $LIBERTY_GROUP present"
echo "  ========================================"

# ================================================================
# PART 2 — APPLY CSFSERV PERMITS
# (only reached for HARDWARE with all checks passing)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 5 ICSF: Applying CSFSERV Permits"
echo "  ========================================"

PERMIT_FAIL=0

# ----------------------------------------------------------------
# Step A: CSFRNGL — all 4 IDs (Liberty + Angel user and group)
# Required for TLS session key random gen (Liberty) and
# SAF auth token nonce (Angel)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: PERMIT CSFRNGL (all 4 IDs)"
echo "    Required: TLS random gen (Liberty) + SAF auth nonce (Angel)"
echo "  ----------------------------------------"

for ID in "$LIBERTY_USER" "$LIBERTY_GROUP" "$ANGEL_USER" "$ANGEL_GROUP"; do
    tsocmd "PERMIT CSFRNGL CLASS(CSFSERV) ID($ID) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT CSFRNGL ID($ID) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then PERMIT_FAIL=1; fi
done

# ----------------------------------------------------------------
# Step B: Crypto profiles — Liberty user and group only
# CSFOWH (SHA hash), CSFPKI (RSA key import),
# CSFIQF (symmetric wrap), CSFPKG (PKA key gen)
# CSFDSV (digital signature verify), CSFDSG (digital signature generate),
# CSFPKX (PKA key extract)
# Confirmed list verified by ICH408I audit on hardware
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: PERMIT crypto profiles (Liberty user+group only)"
echo "    CSFOWH, CSFPKI, CSFIQF, CSFPKG, CSFDSV, CSFDSG, CSFPKX"
echo "  ----------------------------------------"

for PROF in "CSFOWH" "CSFPKI" "CSFIQF" "CSFPKG" "CSFDSV" "CSFDSG" "CSFPKX"; do
    echo ""
    echo "    $PROF:"
    for ID in "$LIBERTY_USER" "$LIBERTY_GROUP"; do
        tsocmd "PERMIT $PROF CLASS(CSFSERV) ID($ID) ACCESS(READ)"
        echo $? > "$RCFILE"
        PERM_RC=$(cat "$RCFILE")
        rm -f "$RCFILE"
        echo "      PERMIT $PROF ID($ID) : RC=$PERM_RC"
        if [ "$PERM_RC" != "0" ]; then PERMIT_FAIL=1; fi
    done
done

# ----------------------------------------------------------------
# Step C: SETROPTS RACLIST(CSFSERV) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: SETROPTS RACLIST(CSFSERV) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(CSFSERV) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(CSFSERV) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$PERMIT_FAIL" = "1" ]; then
    echo "    RESULT : ONE OR MORE PERMITS FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "ICSF-PERMIT-FAILED: One or more CSFSERV PERMIT commands failed. See output above."
    exit 8
fi

echo "    RESULT         : ALL CSFSERV PERMITS APPLIED"
echo "    CSFRNGL        : $LIBERTY_USER $LIBERTY_GROUP $ANGEL_USER $ANGEL_GROUP"
echo "    CSFOWH/PKI/IQF/PKG/DSV/DSG/PKX: $LIBERTY_USER $LIBERTY_GROUP"
echo "    RACLIST        : Refreshed"
echo "  ========================================"
echo ""
echo "Phase 5 ICSF complete. CSFSERV permits applied."
exit 0
