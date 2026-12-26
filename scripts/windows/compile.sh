#!/bin/bash
set -e
export CXX=$PWD/llvm/bin/x86_64-w64-mingw32-clang++
export FLAGS="-std=c++17 -O2 -DNDEBUG -DRELEASE -DUNICODE -D_UNICODE -DNOMINMAX -I. -fms-extensions -Wno-pragma-pack -Wno-multichar"
mkdir -p obj
printf '%s\n' base/source/{baseiids,fbuffer,fdebug,fobject,fstreamer,fstring,updatehandler}.cpp base/thread/source/{flock,fcondition}.cpp pluginterfaces/base/*.cpp public.sdk/source/{main/{dllmain,pluginfactory,moduleinit},common/{commoniids,pluginview},vst/{vstaudioeffect,vstbus,vstcomponent,vstcomponentbase,vsteditcontroller,vstinitiids,vstparameters,vstpresetfile}}.cpp | xargs -P 4 -n1 bash -c 'if [[ ! -e obj/$(basename "$0").o ]]; then "$CXX" $FLAGS -c "$0" -o obj/$(basename "$0").o; fi'
for role in Bass Chord;do
 "$CXX" $FLAGS -I"$role" -shared -static -s "$role/Instrument.cpp" obj/*.o -lole32 -luuid -lversion -o "$W/$role.vst3"
done
llvm/bin/x86_64-w64-mingw32-clang -O2 -static -s -municode -I. decode.c -o "$W/decode.exe"
