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
//COPYSRV  EXEC PGM=IEBGENER,MEMLIMIT=0M
//SYSUT2   DD DISP=SHR,
//            DSN=${instance-CYR_proclib_dsname}(${instance-CYR_server_proc_name})
//SYSPRINT DD SYSOUT=*
//SYSIN    DD *
//SYSUT1   DD DATA,DLM='@@'
//${instance-CYR_server_proc_name} PROC PARMS='${instance-CYR_server_name}'
//*------------------------------------------------------------------
//* zCDI WebSphere Liberty Server STC Procedure
//*------------------------------------------------------------------
//* PARMS   - Server Instance Name (${instance-CYR_server_name})
//* WLPHOME - Path to WebSphere Liberty Runtime Root
//*------------------------------------------------------------------
// SET WLPHOME='${instance-CYR_liberty_install_dir}'
//*
//STEP1    EXEC PGM=BPXBATSL,REGION=0M,TIME=NOLIMIT,
//  PARM='PGM &WLPHOME./lib/native/zos/s390x/bbgzsrv --clean &PARMS.'
//STDOUT   DD SYSOUT=*
//STDERR   DD SYSOUT=*
//STDIN    DD DUMMY
//STDENV   DD *
_BPX_SHAREAS=YES
_EDC_ADD_ERRNO2=1
JAVA_HOME=${instance-CYR_java_home}
WLP_USER_DIR=${instance-CYR_config_dir}
WLP_OUTPUT_DIR=${instance-CYR_runtime_dir}
//*
// PEND
@@
/*
