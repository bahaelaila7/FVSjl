C     Driver-golden for HVSEL (PPE multistand harvest selection).
C     Reads synthetic policy-1 inputs, calls the REAL hvsel.f, dumps IHVSTA + HVPART.
C     Options off: LHVMXC=F, LHIER=F, LHVUNT=F, IHVEXT=0, LHVOUT=F, JOHVDS=0.
      PROGRAM DRVHVEXT
      IMPLICIT NONE
      INCLUDE 'PRGPRM.F77'
      INCLUDE 'PPEPRM.F77'
      INCLUDE 'PPHVCM.F77'
      INCLUDE 'PPCNTL.F77'
      INTEGER I,NC,IPART
      REAL TRG,PR,YS,YT
      CHARACTER*3 CPRT
C     --- zero / defaults ---
      DO 5 I=1,MXHRVP
        IHVTAB(I,1)=0
        IHVTAB(I,2)=0
        IHVTAB(I,3)=0
        LHVOUT(I)=.FALSE.
        JOHVDS(I)=0
        TRGETS(I)=0.0
        HVPART(I)=0.0
    5 CONTINUE
      LHVDEB=.FALSE.
      LHVMXC=.FALSE.
      LHIER =.FALSE.
      LHVUNT=.FALSE.
      IHVEXT=0
      JOPPRT=6
      MICYC =2
      DO 6 I=1,MAXCY1
        MIY(I)=1990+(I-1)*10
    6 CONTINUE
C     --- read a case: NOSTND, LPRTCT(0/1), TARGET ---
      READ (5,*) NOSTND, IPART, TRG, IHVEXT
      LPRTCT = (IPART.NE.0)
      IXHRVP = 1
      IHVTAB(1,1)=1
      TRGETS(1)=TRG
      DO 10 I=1,NOSTND
        READ (5,*) PR, YS, YT
        HVPRI(I,1)=PR
        HVYLDS(I,1)=YS
        HVTHIN(I,1)=YT
        IHVSTA(I,1)=1
        MGMIDS(I)='NONE'
        WRITE (STDIDS(I),'(''ST'',I0)') I
        LNSETS(I)=-1
   10 CONTINUE
C     --- run the selection ---
      CALL HVSEL
C     --- dump: per-stand IHVSTA, then HVPART hex ---
      DO 20 I=1,NOSTND
        WRITE (6,'(''IHVSTA '',I6,1X,I3)') I, IHVSTA(I,1)
   20 CONTINUE
      WRITE (6,'(''HVPART '',Z8)') HVPART(1)
      END
