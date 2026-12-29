      PROGRAM FMTDRV
C     Reference output for src/io/fortran_format.jl (test/unit/test_fortran_format.jl reads the same cases).
      REAL X(24)
      INTEGER I,J(6)
      CHARACTER*3 S(4)
      REAL*8 D
      DATA X/0.,-0.,.05,.15,.25,.35,.45,.5,1.5,2.5,-.04,.999,9.95,99.95,
     & 1234.5,-1234.56,1.E6,1.E-6,3.1415927,-.5,123456.7,.1,1.E10,9.5/
      DATA J/0,7,-7,123,-1234,99999/, S/'AB ','XYZ','---','Q  '/
      DO 10 I=1,24
      WRITE(*,900) X(I),X(I),X(I),X(I),X(I)
  900 FORMAT('F|',F5.0,'|',F7.1,'|',F4.2,'|',F8.3,'|',F3.1,'|')
      WRITE(*,901) X(I),X(I),X(I),X(I)
  901 FORMAT('E|',E15.6,'|',1PE12.4,'|',0PE10.3,'|',G12.5,'|')
   10 CONTINUE
      DO 20 I=1,6
   20 WRITE(*,902) J(I),J(I),J(I),J(I),J(I).GT.0
  902 FORMAT('I|',I3,'|',I5,'|',I6.4,'|',I2,'|',L3,'|')
      WRITE(*,903) S,(S(I),J(I),I=1,4)
  903 FORMAT(' ',A,'|',A5,'|',A2,T30,A3,T5,'#',TR3,'+',TL2,'-'/
     & 2(1X,A3,'=',I4,:,';'))
      WRITE(*,904) (X(I),I=1,10)
  904 FORMAT(/'HEAD',3(F6.2,','),5X)
      WRITE(*,905) (I,X(I),I=1,5)
  905 FORMAT('REV',2(I3,F6.2),' END'//)
      WRITE(*,906)
  906 FORMAT(T6,'IT''S',3('-'),2(2('='),'+'),12X)
      WRITE(*,907) 1,2,3,4,5,6,7
  907 FORMAT('A',I2,/,(' B',3I2))
      D=2.675D0
      WRITE(*,908) D,D,1.D0/3.D0
  908 FORMAT(F6.2,F10.4,F20.15)
      WRITE(*,909) 1.5D0,-0.25D0,0.D0,1.D123,3.14159265358979D-7
  909 FORMAT(' S: ',5D20.10)
      END
