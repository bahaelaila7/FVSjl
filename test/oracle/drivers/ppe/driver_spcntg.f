C     Driver-golden for SPCNTG (contiguous clearcut acres, spcntg.f).
C     Stubs SPLAAR/SPNBBD over a controlled area array + adjacency matrix.
C     Reads: N; AREA(1..N); M adjacency lines "i j border"; NLST; ISDWK1(1..NLST).
C     Dumps: CONTIG (Z8 hex), NNEIG, and the reordered ISDWK1.
      PROGRAM DRVSPC
      IMPLICIT NONE
      INTEGER MAXST
      PARAMETER (MAXST=200)
      REAL AREA(MAXST), ADJ(MAXST,MAXST), CONTIG
      COMMON /SPCTL/ AREA, ADJ
      INTEGER ISDWK1(MAXST), N, M, NLST, NNEIG, IRC, I, J, K
      REAL B
      READ (5,*) N
      DO I=1,MAXST
        AREA(I)=0.0
        DO J=1,MAXST
          ADJ(I,J)=-1.0
        ENDDO
      ENDDO
      DO I=1,N
        READ (5,*) AREA(I)
      ENDDO
      READ (5,*) M
      DO K=1,M
        READ (5,*) I,J,B
        ADJ(I,J)=B
        ADJ(J,I)=B
      ENDDO
      READ (5,*) NLST
      DO I=1,NLST
        READ (5,*) ISDWK1(I)
      ENDDO
      CALL SPCNTG (ISDWK1,NLST,NNEIG,CONTIG,IRC)
      WRITE (6,'(''CONTIG '',Z8)') CONTIG
      WRITE (6,'(''NNEIG '',I5,'' IRC '',I2)') NNEIG,IRC
      DO I=1,NLST
        WRITE (6,'(''ISDWK1 '',I3,1X,I5)') I, ISDWK1(I)
      ENDDO
      END
C     --- stubbed SPLAAR: stand area ---
      SUBROUTINE SPLAAR (IST,X,IRC)
      IMPLICIT NONE
      INTEGER MAXST
      PARAMETER (MAXST=200)
      REAL AREA(MAXST), ADJ(MAXST,MAXST), X
      COMMON /SPCTL/ AREA, ADJ
      INTEGER IST, IRC
      X = AREA(IST)
      IRC = 0
      RETURN
      END
C     --- stubbed SPNBBD: shared border length between I,J (>=0 if neighbors) ---
      SUBROUTINE SPNBBD (I,J,X,IRC)
      IMPLICIT NONE
      INTEGER MAXST
      PARAMETER (MAXST=200)
      REAL AREA(MAXST), ADJ(MAXST,MAXST), X
      COMMON /SPCTL/ AREA, ADJ
      INTEGER I, J, IRC
      X = ADJ(I,J)
      IRC = 0
      RETURN
      END
