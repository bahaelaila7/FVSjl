"""FVS from Python: the routines of FVS<variant>.so, called with ctypes."""
import ctypes
from ctypes import byref, c_char_p, c_double, c_int, c_size_t, create_string_buffer


def text(s):
    """FVS pads names with blanks in place, so they need room."""
    return create_string_buffer(s.encode(), 32)


class FVS:
    def __init__(self, library):
        self.lib = ctypes.CDLL(library)

    def start(self, command_line):
        """Command line of FVS, for example "--keywordfile=stand.key"."""
        code, line = c_int(), command_line.encode()
        self.lib.fvssetcmdline_(c_char_p(line), byref(c_int(len(line))), byref(code), c_size_t(len(line)))
        if code.value:
            raise RuntimeError(f"FVS returned {code.value}")

    def stop_at(self, point, year):
        """Stop point 1 to 7; year -1: in every cycle."""
        self.lib.fvssetstoppointcodes_(byref(c_int(point)), byref(c_int(year)))

    def run(self):
        """Continue to the next stop. False when all stands are finished."""
        code = c_int()
        self.lib.fvs_(byref(code))
        return code.value == 0

    def at_end_of_stand(self):
        code = c_int()
        self.lib.fvsgetrestartcode_(byref(code))
        return code.value == 100

    def sizes(self):
        """Trees, cycles, plots, and the largest numbers of trees, species, plots and cycles."""
        v = [c_int() for _ in range(7)]
        self.lib.fvsdimsizes_(*map(byref, v))
        return [x.value for x in v]

    def trees(self, name, values=None):
        """Read an attribute of all trees ("dbh", "tpa", "ht", ...), or change it."""
        n = self.sizes()[0]
        data, code = (c_double * n)(*(values or [])), c_int()
        action = "get" if values is None else "set"
        self.lib.fvsTreeAttrC(text(name), byref(c_int(len(name))), text(action), byref(c_int(n)), data, byref(code))
        if code.value:
            raise RuntimeError(f"{name}: FVS returned {code.value}")
        return list(data)

    def value(self, name):
        """A variable of the Event Monitor, such as "bba" (basal area) or "year"."""
        x, code = c_double(), c_int()
        self.lib.fvsEvmonAttrC(text(name), byref(c_int(len(name))), text("get"), byref(x), byref(code))
        if code.value:
            raise RuntimeError(f"{name}: FVS returned {code.value}")
        return x.value

    def add_activity(self, year, code, parameters):
        """Schedule an activity, for example 225 = THINBBA."""
        p, rc = (c_double * len(parameters))(*parameters), c_int()
        self.lib.fvsaddactivity_(byref(c_int(year)), byref(c_int(code)), p, byref(c_int(len(parameters))), byref(rc))
        if rc.value:
            raise RuntimeError(f"activity {code}: FVS returned {rc.value}")
