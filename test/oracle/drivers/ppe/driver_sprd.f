C     Driver-golden for the IHVEXT read-back: SPRDRD reads PPE_FFERdAccess.txt, SPRDIS
C     looks up each stand's priority. Dumps the per-stand priority (Z8 hex) + IRC.
      PROGRAM DRVSPRD
      IMPLICIT NONE
      INCLUDE 'PRGPRM.F77'
      INCLUDE 'PPEPRM.F77'
      INCLUDE 'PPSPRD.F77'
      INCLUDE 'PPCNTL.F77'
      INTEGER I, NRECS, IRC
      REAL A
      NOSTND = 3
      STDIDS(1) = 'STANDA'
      STDIDS(2) = 'STANDB'
      STDIDS(3) = 'STANDC'
      OPEN (83, FILE='PPE_FFERdAccess.txt', STATUS='OLD')
      CALL SPRDIT
      CALL SPRDRD (1.0, 83, NRECS, IRC)
      CLOSE (83)
      WRITE (6,'(''NRECS '',I4,'' IRC '',I2)') NRECS, IRC
      DO I = 1, NOSTND
        CALL SPRDIS (STDIDS(I), A, IRC)
        WRITE (6,'(''PRI '',I2,1X,Z8,'' IRC '',I2)') I, A, IRC
      ENDDO
      END
