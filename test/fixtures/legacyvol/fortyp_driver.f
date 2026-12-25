      PROGRAM FTDRV
C make_goldens.py SET=fortyp: vbase/fortyp.f alone, with the stocking array S given instead of computed by STKVAL. One line per stand on
C unit 5: KODFOR ISTATE ICNTY TLAT TLONG N (GROUP STOCKING)*N. Writes IFORTP.
C gfortran-16 -std=legacy -w -I<v>/common -Icommon fortyp_driver.f vbase/fortyp.f   (v = sn, ie: the two sides of fortyp.f:149, :841)
      INCLUDE 'PRGPRM.F77'
      INCLUDE 'PLOT.F77'
      INCLUDE 'CONTRL.F77'
      INCLUDE 'VARCOM.F77'
      REAL SS(210),V(20),DUM
      INTEGER N,I,K(20)
      COMMON /FTDR/ SS
      CHARACTER*2 VAR
      CALL GETARG(1,VAR)
      VARACD=VAR
      JOSTND=6
   10 READ(5,*,END=99) KODFOR,ISTATE,ICNTY,TLAT,TLONG,N,
     & (K(I),V(I),I=1,N)
      DO I=1,210
        SS(I)=0.
      ENDDO
      DO I=1,N
        SS(K(I))=V(I)
      ENDDO
      IFORTP=0
      LFLAGV=.FALSE.
      LSTART=.FALSE.
      ICYC=1
      CALL FORTYP(2,DUM)
      WRITE(6,'(I4)') IFORTP
      GOTO 10
   99 END
      SUBROUTINE STKVAL(S)
      REAL S(210),SS(210)
      COMMON /FTDR/ SS
      S=SS
      END
      SUBROUTINE DBCHK(L,A,I,J)
      LOGICAL L
      CHARACTER*(*) A
      L=.FALSE.
      END
