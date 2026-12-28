C     Every pair of stands of each case through SPNBRD, C26SRT, SPNBEX and SPNBBD.
      PROGRAM DRV
      INCLUDE 'PRGPRM.F77'
      INCLUDE 'PPEPRM.F77'
      INCLUDE 'PPSPNB.F77'
      CHARACTER*26 CIDS(MXSTND)
      INTEGER ISRT(MXSTND),N,I,J,NREC,IRC,JRC
      REAL SCALE,X
   10 READ (5,'(5X,I5,F10.0)',END=90) N,SCALE
      DO I=1,N
        READ (5,'(A26)') CIDS(I)
      ENDDO
      DO I=1,MXNBS
        NBID2(I)=0
      ENDDO
      NIDS=0
      CALL SPNBRD (SCALE,5,NREC,IRC)
      CALL C26SRT (N,CIDS,ISRT,.TRUE.)
      CALL SPNBEX (CIDS,N,ISRT,JRC)
      WRITE (6,'(A,3I5)') 'CASE',NREC,IRC,JRC
      DO I=1,N
        DO J=1,N
          CALL SPNBBD (I,J,X,IRC)
          IF (IRC.EQ.0) WRITE (6,'(2I5,F10.2)') I,J,X
        ENDDO
      ENDDO
      GOTO 10
   90 END
