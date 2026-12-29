"What the compiled library holds: FVSjl and the two entries that fvsjl_call.c uses. See docs/guide/LIBRARY.md."
module FVSjlLib
using FVSjl

"The directory with `data/` and `deps/` beside the library."
Base.@ccallable function fvsjl_set_root(dir::Cstring)::Cvoid
    FVSjl.set_root!(unsafe_string(dir))
    return
end
"Routine `k` of FVSjl.LIB_CALLS for the variant, with the addresses of its arguments."
Base.@ccallable function fvsjl_library_call(variant::Cstring, k::Cint, args::Ptr{Ptr{Cvoid}})::Cvoid
    FVSjl.library_call(unsafe_string(variant), Int(k), args)
    return
end
end
