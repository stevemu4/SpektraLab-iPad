//  What Swift sees of the engine: its C ABI, declared on every SDK and called only where
//  `SPK_ENGINE` is set (the engine is linked there).

#include "spektralab/spk_engine.h"

//  The library helper's loop, linked into the iPad build only (HelperProcess.swift calls it there).
#include "spklib_serve.h"
