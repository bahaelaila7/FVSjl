C     Driver-golden for LBUNIN (label-set union). Reads SET1 (line1), SET2 (line2);
C     prints "UNION <lnunin> <kode>|<union string>".
      PROGRAM DRVUNI
      IMPLICIT NONE
      CHARACTER*250 S1, S2, UN
      INTEGER L1, L2, LU, KODE
      S1=' '
      S2=' '
      READ(5,'(A)') S1
      READ(5,'(A)') S2
      L1=LEN_TRIM(S1)
      L2=LEN_TRIM(S2)
      CALL LBUNIN (L1,S1,L2,S2,LU,UN,KODE)
      WRITE(6,'(''UNION '',I4,1X,I2,''|'',A)') LU, KODE, UN(1:MAX(1,LU))
      END
