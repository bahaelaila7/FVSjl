      PROGRAM CRWDRV
C make_goldens.py SET=fmcroww: fire/base/fmcroww.f alone. One tree per line on unit 5: SPI D H IC HP SG. Writes XV(0:5) in hex.
C gfortran-16 -std=legacy -w fmcroww_driver.f fire/base/fmcroww.f base/algslp.f
      INTEGER SPI,IC,J
      REAL D,H,HP,SG,XV(0:5)
   10 READ(5,*,END=99) SPI,D,H,IC,HP,SG
      DO J=0,5
        XV(J)=0.
      ENDDO
      CALL FMCROWW(SPI,D,H,0,IC,HP,SG,XV)
      WRITE(6,'(6(Z8.8,1X))') XV
      GOTO 10
   99 END
      SUBROUTINE NATCRS
      STOP 'aspen group: not driven'
      END
