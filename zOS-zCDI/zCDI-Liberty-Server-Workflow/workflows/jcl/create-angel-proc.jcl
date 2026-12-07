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
//COPYANG  EXEC PGM=IEBGENER,MEMLIMIT=0M
//SYSUT2   DD DISP=SHR,
//            DSN=${instance-CYR_proclib_dsname}(${instance-CYR_angel_proc_name})
//SYSPRINT DD SYSOUT=*
//SYSIN    DD *
//SYSUT1   DD DATA,DLM='@@'
//${instance-CYR_angel_proc_name} PROC PARMS='',COLD=N,
//        NAME='${instance-CYR_angel_proc_name}',SAFLOG=N
//*------------------------------------------------------------------
//* zCDI WebSphere Liberty Angel Process STC Procedure
//*------------------------------------------------------------------
//* WLPHOME - Path to WebSphere Liberty Runtime Root
//*------------------------------------------------------------------
// SET WLPHOME='${instance-CYR_liberty_install_dir}'
//*
//STEP1   EXEC PGM=BPXBATA2,REGION=0M,TIME=NOLIMIT,
//   PARM='PGM &WLPHOME./lib/native/zos/s390x/bbgzangl COLD=&COLD 
//             NAME=&NAME &PARMS SAFLOG=&SAFLOG'
//STDOUT    DD SYSOUT=*
//STDERR    DD SYSOUT=*
// PEND
@@
/*
