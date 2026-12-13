@echo off
REM Maven voor Windows-JDK (Eclipse Temurin 21) — roep vanuit bash:
REM   cmd.exe /c "C:\Users\tonyl\TM_AR_Mobile\KitchenSync-V3\scripts\run-mvn.bat" [mvn-args...]
REM (de .bat krijgt zijn CWD van de roeper; run-mvn.sh cd't al naar de servicedir)
set "JAVA_HOME=C:\Program Files\Eclipse Adoptium\jdk-21.0.13.10002-hotspot"
call "C:\Maven\bin\mvn.cmd" %*
exit /b %ERRORLEVEL%
