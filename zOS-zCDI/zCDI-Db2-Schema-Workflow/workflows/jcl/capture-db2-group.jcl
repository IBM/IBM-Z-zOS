//*                                                                   */
//* Copyright 2026 IBM Corp.                                          */
//*                                                                   */
//* Licensed under the Apache License, Version 2.0 (the "License");   */
//* you may not use this file except in compliance with the License.  */
//* You may obtain a copy of the License at                           */
//*                                                                   */
//* http://www.apache.org/licenses/LICENSE-2.0                        */
//*                                                                   */
//* Unless required by applicable law or agreed to in writing,        */
//* software distributed under the License is distributed on an       */
//* "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND,      */
//* either express or implied. See the License for the specific       */
//* language governing permissions and limitations under the License. */
//*                                                                   */
//**********************************************************************/
//* zCDI Db2 Schema Provisioning - Phase 1a
//* 1. Capture -DISPLAY GROUP for subsystem ${instance-CYR_DB2_SUBSYSTEM}
//* 2. Query SYSIBM.SYSROUTINES for SYSPROC.DSNUTILU WLM environment
//* 3. Generate SDSF command for detected WLM environment
//* 4. Query WLM application environment status via SDSF
//* 5. Verify WLM environment is in AVAILABLE or ACTIVE state
//*
//* Step 1 output goes to USS work file for Phase 1b.
//* Steps 2-5 dynamically verify DSNUTILU and its WLM environment.
//* Intermediate work files for Steps 2-4 are cleaned up on completion.
//* Read-only: no SQL changes are made to Db2.
//**********************************************************************/
//DB2GRP   EXEC PGM=IKJEFT01,DYNAMNBR=20,REGION=0M
// EXPORT SYMLIST=*
// SET ZFSFILE='zosmf-${_workflow-workflowKey}'
//STEPLIB  DD DISP=SHR,DSN=${instance-CYR_DB2_HLQ}.SDSNLOAD
//SYSTSPRT DD PATH='${instance-CYR_DB2_TEMP_DIR}/&ZFSFILE..db2grp',
//            PATHOPTS=(OWRONLY,OCREAT,OTRUNC),
//            PATHMODE=(SIRUSR,SIWUSR),
//            FILEDATA=TEXT,RECFM=VB,LRECL=255
//SYSPRINT DD SYSOUT=*
//SYSUDUMP DD SYSOUT=*
//SYSTSIN  DD *
 DSN SYSTEM(${instance-CYR_DB2_SUBSYSTEM})
 -DISPLAY GROUP
 END
/*
// IF (RC <= 4) THEN
//DSNUTILU EXEC PGM=IKJEFT01,DYNAMNBR=20,REGION=0M
//STEPLIB  DD DISP=SHR,DSN=${instance-CYR_DB2_HLQ}.SDSNLOAD
//         DD DISP=SHR,DSN=${instance-CYR_DB2_RUNLIB}
//SYSTSPRT DD SYSOUT=*
//SYSPRINT DD PATH='${instance-CYR_DB2_TEMP_DIR}/&ZFSFILE..wlmout',
//            PATHOPTS=(OWRONLY,OCREAT,OTRUNC),
//            PATHMODE=(SIRUSR,SIWUSR),
//            FILEDATA=TEXT,RECFM=VB,LRECL=255
//SYSUDUMP DD SYSOUT=*
//SYSTSIN  DD *
 DSN SYSTEM(${instance-CYR_DB2_SUBSYSTEM})
 RUN PROGRAM(DSNTEP2) PLAN(${instance-CYR_DB2_PLAN}) -
     LIB('${instance-CYR_DB2_RUNLIB}')
 END
//SYSIN    DD *
SELECT NAME, SCHEMA, WLM_ENVIRONMENT
  FROM SYSIBM.SYSROUTINES
 WHERE NAME = 'DSNUTILU'
   AND SCHEMA = 'SYSPROC';
/*
// ENDIF
// IF (RC <= 4) THEN
//GENCMD   EXEC PGM=BPXBATCH
//STDOUT   DD SYSOUT=*
//STDERR   DD SYSOUT=*
//STDPARM  DD *
SH WF=${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.wlmout;
INF=${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.isfin;
WLM=$(grep "1_|" $WF 2>/dev/null | tail -1 | awk '{print $2}');
if [ -n "$WLM" ]; then
  echo "/D WLM,APPLENV=$WLM" > $INF;
else
  > $INF;
fi;
/*
//DISPWLM  EXEC PGM=ISFAFD
//ISFOUT   DD PATH='${instance-CYR_DB2_TEMP_DIR}/&ZFSFILE..statout',
//            PATHOPTS=(OWRONLY,OCREAT,OTRUNC),
//            PATHMODE=(SIRUSR,SIWUSR),
//            FILEDATA=TEXT,RECFM=VB,LRECL=255
//ISFIN    DD PATH='${instance-CYR_DB2_TEMP_DIR}/&ZFSFILE..isfin',
//            PATHOPTS=(ORDONLY),
//            FILEDATA=TEXT
/*
//CHKWLM   EXEC PGM=BPXBATCH
//STDOUT   DD SYSOUT=*
//STDERR   DD SYSOUT=*
//STDPARM  DD *
SH WF=${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.wlmout;
SF=${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.statout;
INF=${instance-CYR_DB2_TEMP_DIR}/zosmf-${_workflow-workflowKey}.isfin;
echo "=== DSNUTILU Catalog Query Result ===";
cat $WF;
echo "";
if [ ! -s "$WF" ]; then
  echo "DSNUTILU QUERY FAILED - No query output produced.";
  rm -f $WF $SF $INF;
  exit 1;
fi;
if grep -qE "SQLCODE *=[ -]|DSNT408I|DSNE" $WF; then
  echo "DSNUTILU QUERY FAILED - SQL or DSN error occurred.";
  echo "Verify CYR_DB2_PLAN and SELECT on SYSIBM.SYSROUTINES.";
  rm -f $WF $SF $INF;
  exit 1;
fi;
WLM=$(grep "1_|" $WF 2>/dev/null | tail -1 | awk '{print $2}');
if [ -z "$WLM" ]; then
  echo "Detected WLM Environment: (none)";
  echo "WLM CHECK FAILED - SYSPROC.DSNUTILU not found in catalog";
  echo "Please contact your Db2 Administrator to enable DSNUTILU.";
  echo "IBM zCDI requires SYSPROC.DSNUTILU enabled for Db2 utilities.";
  rm -f $WF $SF $INF;
  exit 1;
fi;
echo "=== WLM Display Output ===";
cat $SF;
echo "";
echo "Detected WLM Environment: $WLM";
if [ ! -s "$SF" ] || ! grep -q "$WLM" $SF 2>/dev/null; then
  echo "WLM DISPLAY FAILED - Could not get status from SDSF.";
  echo "Verify SDSF and OPERCMDS authority for /D WLM.";
  rm -f $WF $SF $INF;
  exit 1;
fi;
if grep "$WLM" $SF 2>/dev/null | grep -qiE "AVAILABLE|ACTIVE"; then
  echo "WLM CHECK PASSED - $WLM is in AVAILABLE/ACTIVE state";
  rm -f $WF $SF $INF;
  exit 0;
elif grep "$WLM" $SF 2>/dev/null | grep -qi "STOPPED"; then
  echo "Detected WLM State      : STOPPED";
  echo "WLM CHECK FAILED - $WLM is STOPPED (expected AVAILABLE/ACTIVE)";
  echo "Resume using: /V WLM,APPLENV=$WLM,RESUME";
  rm -f $WF $SF $INF;
  exit 1;
else
  echo "WLM CHECK FAILED - $WLM is not in AVAILABLE or ACTIVE state";
  echo "Resume using: /V WLM,APPLENV=$WLM,RESUME";
  rm -f $WF $SF $INF;
  exit 1;
fi;
/*
// ENDIF
