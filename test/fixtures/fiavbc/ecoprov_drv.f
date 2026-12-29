C     FIAVBC test driver: NVB_EcoProv (nsvb.f:1304) for every region, forest and district number, as runs of equal
C     provinces over REGN*10000+FORST*100+DIST, and NVB_AvgCR (nsvb.f:1252) for a softwood and a hardwood in every division.
C     make_goldens.py links it against the strict SN objects and writes ecoprov_drv.golden.
      PROGRAM ECODRV
      IMPLICIT NONE
      INTEGER R,F,D,P,LAST,I
      CHARACTER*2 FO,DI
      REAL CR1,CR2
      LAST=-1
      DO R=1,11
      DO F=0,99
      DO D=0,99
        WRITE(FO,'(I2.2)') F
        WRITE(DI,'(I2.2)') D
        CALL NVB_EcoProv(R,FO,DI,P)
        IF(P.NE.LAST) WRITE(*,'(A,1X,I6,1X,I5)') 'PROV',
     &    R*10000+F*100+D,P
        LAST=P
      ENDDO
      ENDDO
      ENDDO
      DO P=0,1400,10
        CR1=0.
        CR2=0.
        CALL NVB_AvgCR(P,122,CR1)
        CALL NVB_AvgCR(P,802,CR2)
        WRITE(*,'(A,1X,I5,2(1X,Z8.8))') 'CR',P,CR1,CR2
      ENDDO
      END
