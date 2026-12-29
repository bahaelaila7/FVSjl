# ffmt (src/io/fortran_format.jl) against gfortran: test/fixtures/fortran_format/fmt_drv.f and its output fmt_drv.golden
# (gfortran-16 -std=legacy fmt_drv.f). The FORMATs below are those of the driver.
using Test, FVSjl
@testset "Fortran FORMAT output vs gfortran" begin
    f = FVSjl.ffmt
    X = Float32[0, -0.0, .05, .15, .25, .35, .45, .5, 1.5, 2.5, -.04, .999, 9.95, 99.95, 1234.5, -1234.56, 1f6, 1f-6, 3.1415927,
                -.5, 123456.7, .1, 1f10, 9.5]
    J = [0, 7, -7, 123, -1234, 99999]; S = ["AB ", "XYZ", "---", "Q  "]
    io = IOBuffer()
    for x in X
        f(io, "('F|',F5.0,'|',F7.1,'|',F4.2,'|',F8.3,'|',F3.1,'|')", x, x, x, x, x)
        f(io, "('E|',E15.6,'|',1PE12.4,'|',0PE10.3,'|',G12.5,'|')", x, x, x, x)
    end
    for j in J; f(io, "('I|',I3,'|',I5,'|',I6.4,'|',I2,'|',L3,'|')", j, j, j, j, j > 0); end
    f(io, "(' ',A,'|',A5,'|',A2,T30,A3,T5,'#',TR3,'+',TL2,'-'/2(1X,A3,'=',I4,:,';'))", S, [(S[i], J[i]) for i in 1:4])
    f(io, "(/'HEAD',3(F6.2,','),5X)", X[1:10])
    f(io, "('REV',2(I3,F6.2),' END'//)", [(i, X[i]) for i in 1:5])
    f(io, "(T6,'IT''S',3('-'),2(2('='),'+'),12X)")
    f(io, "('A',I2,/,(' B',3I2))", 1:7)
    f(io, "(F6.2,F10.4,F20.15)", 2.675, 2.675, 1 / 3)
    f(io, "(' S: ',5D20.10)", 1.5, -0.25, 0.0, 1e123, 3.14159265358979e-7)
    got = split(String(take!(io)), '\n'); ref = split(read(joinpath(@__DIR__, "..", "fixtures", "fortran_format", "fmt_drv.golden"), String), '\n')
    @test length(got) == length(ref)
    for (g, r) in zip(got, ref); @test g == r; end
    @test_throws ArgumentError f("(I5)", 1.5f0)
end
