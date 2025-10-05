@echo on
set SREC="C:\Program Files\srecord\bin\srec_cat.exe"
set APP="C:\A_sw_workspace\csproject\RX26TAADFM_OTA_3Projects\RX26TAADFM_OTA_App\Bin\RX26TAADFM_OTA_App.bin"
set BOOT="C:\A_sw_workspace\csproject\RX26TAADFM_OTA_3Projects\RX26TAADFM_OTA_Boot\Bin\RX26TAADFM_OTA_Boot.bin"
set OUT="C:\A_sw_workspace\csproject\RX26TAADFM_OTA_3Projects\merged_boot_app.bin"
for %%F in (%APP%)  do if exist %%~F (echo APP : %%~F size=%%~zF)  else echo [ERR] APP missing & goto :end
for %%F in (%BOOT%) do if exist %%~F (echo BOOT: %%~F size=%%~zF) else echo [ERR] BOOT missing & goto :end
%SREC% %APP% -Binary -offset 0x0 %BOOT% -Binary -offset 0x16000 -o %OUT% -Binary
echo RC=%ERRORLEVEL%
for %%F in (%OUT%) do if exist %%~F (echo OUT : %%~F size=%%~zF)
:end
pause
