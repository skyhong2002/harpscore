# HarpScore Windows x64 installer

Build in a clean Linux/WSL directory. Copy the contents of this directory there,
along with the repository LICENSE and plugins/HarpScore (keep that relative path).
Set W to an absolute Windows-accessible output directory. Use Python 3.11+.

* Extract llvm-mingw 20261215 UCRT Ubuntu x86_64 as llvm. Place the MIT Steinberg
  VST3 SDK repositories vst3_base, vst3_pluginterfaces and vst3_public_sdk at
  base, pluginterfaces and public.sdk respectively. Add dr_flac.h from dr_libs.
* In W place the HarpScore sounds-macos-v2 release archive as mac.zip and the
  python.org 3.13.12 Windows x64 embeddable ZIP as py.zip. package.py verifies both.
  Only the lossless sound data is shared with macOS.
* Run `bash compile.sh`, then `python3 package.py`. Copy Setup.cs and build.cmd
  into W. Run build.cmd under Windows with .NET Framework 4.8.
* Close MuseScore. Run HarpScore-Windows-x64.exe in a test account. The optional
  /quiet switch skips the progress and completion windows and returns 0 on success.
  Check extensions/config.json and known_audio_plugins.json in the user's local
  MuseScore/MuseScore4 data folder, including after reinstalling. Compare the
  VST3 records with MuseScore 4.7 --register-audio-plugin on a clean profile.
  Check each instrument in an exported score and confirm a normal process exit.

The installer targets default user folders and preserves existing sound bundles.
It needs no system Python. The embedded Python runtime and SDK notices are
included with the plugins.
