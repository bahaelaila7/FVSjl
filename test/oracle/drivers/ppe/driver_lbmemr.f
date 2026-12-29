C     Driver-golden for LBMEMR (label-set membership) + LB1MEM.
C     Reads MEM (line 1) and SET (line 2); prints RES 1/0.
      PROGRAM DRVLBM
      IMPLICIT NONE
      CHARACTER*250 MEM, SET
      INTEGER LM, LS
      LOGICAL LBMEMR
      MEM=' '
      SET=' '
      READ(5,'(A)') MEM
      READ(5,'(A)') SET
      LM=LEN_TRIM(MEM)
      LS=LEN_TRIM(SET)
      IF (LBMEMR(LM,MEM,LS,SET)) THEN
        WRITE(6,'(''RES 1'')')
      ELSE
        WRITE(6,'(''RES 0'')')
      ENDIF
      END
