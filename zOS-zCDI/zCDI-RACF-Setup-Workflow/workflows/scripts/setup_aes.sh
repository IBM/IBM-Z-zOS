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
# Phase 6a/6b: AES Pre-flight Checks + AES Key Generation (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 6a (check_aes.sh) and Phase 6b (add_aes.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_aes.sh)
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           Branches on CYR_KEY_STORAGE:
#             SOFTWARE: RACDCERT GENCERT SW AES key (KEYUSAGE HANDSHAKE DATAENCRYPT)
#             HARDWARE: RACDCERT GENCERT HW AES key RSA(PKDS) (KEYUSAGE HANDSHAKE DATAENCRYPT)
#                       + RDEFINE CSFKEYS + PERMIT Liberty user/group
#                       + SETROPTS RACLIST(CSFKEYS) REFRESH
#           CONNECT to keyring USAGE(PERSONAL)
#           SETROPTS RACLIST(DIGTRING DIGTCERT) REFRESH
#           Print post-step operator instructions (securityUtility encode)
#
# Variables consumed:
#   CYR_LIBERTY_USERID - Liberty user ID
#   CYR_LIBERTY_GROUP  - Liberty group
#   CYR_KEYRING        - Keyring name
#   CYR_KEY_STORAGE    - Storage mode ('SOFTWARE' or 'HARDWARE')
#   CYR_AES_LABEL      - AES key label
#   CYR_AES_PKDS       - Hardware PKDS label
#   CYR_CERT_OU        - Organization Unit
#   CYR_CERT_COUNTRY   - Country code
#
# successPattern = "Phase 6 AES complete"
# failedPattern  = "RACF-RING-NOT-FOUND"
#                  "RACF-AES-KEY-EXISTS"
#                  "RACF-GENCERT-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

LIBERTY_USER="${instance-CYR_LIBERTY_USERID}"
LIBERTY_GROUP="${instance-CYR_LIBERTY_GROUP}"
KEYRING="${instance-CYR_KEYRING}"
STORAGE="${instance-CYR_KEY_STORAGE}"
AES_LABEL="${instance-CYR_AES_LABEL}"
AES_PKDS="${instance-CYR_AES_PKDS}"
OU_VAL="${instance-CYR_CERT_OU}"
C_VAL="${instance-CYR_CERT_COUNTRY}"
WLP_HOME="${instance-CYR_WLP_HOME}"

RCFILE="/tmp/setupaes_rc_$$.txt"
FAIL=0
MISSING_RING=""
KEY_CONFLICT=""
INPUT_ERR=""

echo "  ========================================"
echo "    Phase 6 AES: Pre-flight + AES Key Creation"
echo "  ========================================"
echo "    Liberty User   : $LIBERTY_USER"
echo "    Keyring Name   : $KEYRING"
echo "    Storage Mode   : $STORAGE"
echo "    AES Key Label  : $AES_LABEL"
if [ "$STORAGE" = "HARDWARE" ]; then
    echo "    AES PKDS Label : $AES_PKDS"
fi
echo "  ========================================"
echo ""
echo "  PURPOSE: Verify prerequisites then generate the Liberty"
echo "  AES password encryption key ($AES_LABEL)."
echo "  This key enables {aes} password encoding in server.env"
echo "  via Liberty zosPasswordEncryptionKey feature."

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: Keyring must exist for Liberty user
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Keyring must exist for Liberty user"
echo "  ----------------------------------------"
echo ""

tsocmd "RACDCERT LISTRING($KEYRING) ID($LIBERTY_USER)"
echo $? > "$RCFILE"
RING_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$RING_RC" = "0" ]; then
    echo "    Ring $KEYRING ID($LIBERTY_USER) : FOUND - OK"
elif [ "$RING_RC" = "4" ]; then
    echo "    Ring $KEYRING ID($LIBERTY_USER) : NOT FOUND - FAIL"
    echo "      Action: Phase 4 Keyring must complete before Phase 6."
    echo "              Keyring must exist before AES key can be connected."
    MISSING_RING="$KEYRING"
    FAIL=1
else
    echo "    Ring $KEYRING ID($LIBERTY_USER) : RACF ERROR (RC=$RING_RC) - FAIL"
    MISSING_RING="$KEYRING"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: Input validation
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] Input validation"
echo "  ----------------------------------------"

if [ "$STORAGE" != "SOFTWARE" ] && [ "$STORAGE" != "HARDWARE" ]; then
    echo "    Invalid CYR_KEY_STORAGE: '$STORAGE' - must be SOFTWARE or HARDWARE"
    INPUT_ERR="STORAGE_MODE_INVALID"
    FAIL=1
elif [ "$STORAGE" = "HARDWARE" ] && [ -z "$AES_PKDS" ]; then
    echo "    MISSING : CYR_KEY_STORAGE=HARDWARE but CYR_AES_PKDS is empty"
    echo "    ACTION  : Provide CYR_AES_PKDS when using HARDWARE mode"
    INPUT_ERR="AES_PKDS_EMPTY"
    FAIL=1
else
    echo "    Storage mode input valid ($STORAGE) - OK"
fi

# ----------------------------------------------------------------
# Check 3: AES key label must be absent under Liberty user
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] AES key label must be absent under Liberty user"
echo "  ----------------------------------------"
echo "  Note: RACF does not support searching all users by label."
echo "  This check verifies the label is absent under $LIBERTY_USER only."
echo "  If Phase 6b fails with IRRD109I, the same Subject DN exists"
echo "  under another user ID - choose a different CYR_AES_LABEL value."
echo ""

tsocmd "RACDCERT LIST(LABEL('$AES_LABEL')) ID($LIBERTY_USER)"
echo $? > "$RCFILE"
KEY_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$KEY_RC" = "4" ]; then
    echo "    Cert '$AES_LABEL' ID($LIBERTY_USER) : absent - OK, will be created"
elif [ "$KEY_RC" = "0" ]; then
    echo "    Cert '$AES_LABEL' ID($LIBERTY_USER) : ALREADY EXISTS - FAIL"
    echo "      Action: AES key '$AES_LABEL' already exists for user $LIBERTY_USER."
    echo "              Run Phase 0 cleanup to delete it, then re-run this step."
    KEY_CONFLICT="$AES_LABEL"
    FAIL=1
else
    echo "    Cert '$AES_LABEL' ID($LIBERTY_USER) : RACF ERROR (RC=$KEY_RC) - FAIL"
    KEY_CONFLICT="$AES_LABEL"
    FAIL=1
fi

# ----------------------------------------------------------------
# Pre-flight result — fail here if any check failed
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    PRE-FLIGHT SUMMARY"
echo "  ========================================"

if [ "$FAIL" = "1" ]; then
    echo "    RESULT   : FAILED - pre-flight checks did not pass"
    echo "    ACTION   : Fix all issues below before re-running this step"
    echo "  ========================================"
    echo ""
    if [ -n "$INPUT_ERR" ]; then
        echo "RACF-INVALID-INPUT: Storage mode input parameter is invalid."
    fi
    if [ -n "$MISSING_RING" ]; then
        echo "RACF-RING-NOT-FOUND: Keyring '$MISSING_RING' not found for user '$LIBERTY_USER' - Phase 4 Keyring must complete first."
    fi
    if [ -n "$KEY_CONFLICT" ]; then
        echo "RACF-AES-KEY-EXISTS: AES key label '$KEY_CONFLICT' already exists for user '$LIBERTY_USER' - run Phase 0 cleanup first."
    fi
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR — proceeding to AES key generation"
echo "    Keyring        : $KEYRING present for $LIBERTY_USER"
echo "    AES Key Label  : '$AES_LABEL' absent - will be created"
echo "  ========================================"

# ================================================================
# PART 2 — GENERATE AND CONNECT AES KEY
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 6 AES: Generating and Connecting AES Key"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# Step A: Generate AES key certificate (self-signed, no CA required)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: RACDCERT GENCERT AES key ($STORAGE)"
echo "    KEYUSAGE(HANDSHAKE DATAENCRYPT)"
echo "  ----------------------------------------"

if [ "$STORAGE" = "SOFTWARE" ]; then
    tsocmd "RACDCERT GENCERT ID($LIBERTY_USER) SUBJECTSDN(CN('$AES_LABEL') O('$OU_VAL') C('$C_VAL')) SIZE(2048) KEYUSAGE(HANDSHAKE DATAENCRYPT) WITHLABEL('$AES_LABEL')"
    echo $? > "$RCFILE"
    GEN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
elif [ "$STORAGE" = "HARDWARE" ]; then
    tsocmd "RACDCERT GENCERT ID($LIBERTY_USER) SUBJECTSDN(CN('$AES_LABEL') O('$OU_VAL') C('$C_VAL')) SIZE(2048) RSA(PKDS('$AES_PKDS')) KEYUSAGE(HANDSHAKE DATAENCRYPT) WITHLABEL('$AES_LABEL')"
    echo $? > "$RCFILE"
    GEN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
fi

if [ "$GEN_RC" = "0" ]; then
    echo "    RACDCERT GENCERT AES : OK (RC=0)"
else
    echo "    RACDCERT GENCERT AES : FAILED (RC=$GEN_RC)"
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# Step A2: If HARDWARE, define & permit CSFKEYS profile
# ----------------------------------------------------------------
if [ "$STORAGE" = "HARDWARE" ] && [ "$CREATE_FAIL" = "0" ]; then
    echo ""
    echo "  ----------------------------------------"
    echo "    Step A2: CSFKEYS Profile for AES PKDS Key Label"
    echo "  ----------------------------------------"

    tsocmd "RDEFINE CSFKEYS $AES_PKDS UACC(NONE)"
    echo $? > "$RCFILE"
    DEF_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    if [ "$DEF_RC" = "0" ] || [ "$DEF_RC" = "4" ]; then
        echo "    RDEFINE CSFKEYS $AES_PKDS : OK (RC=$DEF_RC)"
    else
        echo "    RDEFINE CSFKEYS $AES_PKDS : FAILED (RC=$DEF_RC)"
        CREATE_FAIL=1
    fi

    tsocmd "PERMIT $AES_PKDS CLASS(CSFKEYS) ID($LIBERTY_USER) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT CSFKEYS ID($LIBERTY_USER) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

    tsocmd "PERMIT $AES_PKDS CLASS(CSFKEYS) ID($LIBERTY_GROUP) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT CSFKEYS ID($LIBERTY_GROUP) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

    tsocmd "SETROPTS RACLIST(CSFKEYS) REFRESH"
    echo $? > "$RCFILE"
    SET_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    SETROPTS RACLIST(CSFKEYS) REFRESH : RC=$SET_RC"
fi

# ----------------------------------------------------------------
# Step B: Connect to keyring USAGE(PERSONAL)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: CONNECT AES key to keyring USAGE(PERSONAL)"
echo "  ----------------------------------------"

if [ "$CREATE_FAIL" = "0" ]; then
    tsocmd "RACDCERT ID($LIBERTY_USER) CONNECT(LABEL('$AES_LABEL') RING($KEYRING) USAGE(PERSONAL))"
    echo $? > "$RCFILE"
    CONN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$CONN_RC" = "0" ]; then
        echo "    CONNECT AES key : OK (RC=0)"
    else
        echo "    CONNECT AES key : FAILED (RC=$CONN_RC)"
        CREATE_FAIL=1
    fi
fi

# ----------------------------------------------------------------
# Step C: SETROPTS RACLIST(DIGTRING DIGTCERT) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: SETROPTS RACLIST(DIGTRING DIGTCERT) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(DIGTRING DIGTCERT) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(DIGTRING DIGTCERT) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ]; then
    echo "    RESULT : AES KEY CREATION FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-GENCERT-FAILED: AES key generation or connection failed. See output above."
    exit 8
fi

echo "    RESULT         : AES KEY CREATED AND CONNECTED"
echo "    AES Key Label  : $AES_LABEL under $LIBERTY_USER"
echo "    Connected Ring : $KEYRING USAGE(PERSONAL)"
echo "    RACLIST        : Refreshed"
echo "  ========================================"
echo ""
echo "  ========================================"
echo "    OPERATOR ACTION REQUIRED after this step"
echo "  ========================================"
echo "    Run the following on z/OS USS to generate the {aes} password string."
echo "    The command depends on the key storage mode (CYR_KEY_STORAGE=$STORAGE)."
echo ""

if [ "$STORAGE" = "SOFTWARE" ]; then
    echo "    Storage mode: SOFTWARE — use JCERACFKS (no JVM_ARGS needed)"
    echo ""
    echo "    export WLP_HOME=$WLP_HOME"
    echo "    \$WLP_HOME/bin/securityUtility encode \\"
    echo "      --encoding=aes \\"
    echo "      --keyring=safkeyringjce://$LIBERTY_USER/$KEYRING \\"
    echo "      --keyringType=JCERACFKS \\"
    echo "      --keyLabel=$AES_LABEL \\"
    echo "      <DB2_PASSWORD>"
else
    echo "    Storage mode: HARDWARE — use JCEHYBRIDRACFKS (recommended) via JVM_ARGS"
    echo "    HYBRID uses ICSF hardware crypto with automatic software failover."
    echo ""
    echo "    Verify calling user ID has CSFKEYS READ access first:"
    echo "      tsocmd \"RLIST CSFKEYS $AES_PKDS AUTHUSER\""
    echo ""
    echo "    export WLP_HOME=$WLP_HOME"
    echo "    export JVM_ARGS=\"-Djava.security.properties=<CYR_config_dir>/servers/<CYR_server_name>/java.security\""
    echo "    \$WLP_HOME/bin/securityUtility encode \\"
    echo "      --encoding=aes \\"
    echo "      --keyring=safkeyringjcehybrid://$LIBERTY_USER/$KEYRING \\"
    echo "      --keyringType=JCEHYBRIDRACFKS \\"
    echo "      --keyLabel=$AES_LABEL \\"
    echo "      <DB2_PASSWORD>"
    echo ""
    echo "    NOTE: The java.security file is generated by the Liberty provisioning"
    echo "    workflow Step 4. It must exist before running securityUtility encode."
    echo "    Do NOT pass -Djava.security.properties inline after the command —"
    echo "    use JVM_ARGS only, or it will be misread as the password to encode."
fi

echo ""
echo "    WARNING: Never use --key=$AES_LABEL (raw string)."
echo "    Always use --keyring + --keyringType + --keyLabel."
echo "  ========================================"
echo ""
echo "Phase 6 AES complete. AES password key created and connected."
exit 0
