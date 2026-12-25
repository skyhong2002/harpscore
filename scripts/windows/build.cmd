@echo off
cd /d "%~dp0"
"%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 /codepage:65001 /optimize+ /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /resource:payload.zip,payload /out:HarpScore-Windows-x64.exe Setup.cs
