@echo off
:: OmdaShare Windows Firewall Configuration Script
:: Run as Administrator to allow OmdaShare through Windows Defender Firewall

echo =======================================================
echo          OmdaShare Windows Firewall Setup
echo =======================================================
echo.

net session >nul 2>&1
if %errorLevel% neq 0 (
    echo [ERROR] Administrator privileges required.
    echo Please right-click this script and select "Run as administrator".
    pause
    exit /b 1
)

echo Adding inbound TCP rules for file transfer (53318) and Web Share (53319)...
netsh advfirewall firewall add rule name="OmdaShare Transfer TCP" dir=in action=allow protocol=TCP localport=53318,53319 profile=any >nul

echo Adding inbound UDP rules for peer discovery (53317)...
netsh advfirewall firewall add rule name="OmdaShare Discovery UDP" dir=in action=allow protocol=UDP localport=53317 profile=any >nul

echo.
echo [SUCCESS] Windows Firewall rules added successfully!
echo OmdaShare can now discover and receive files from your phone without cables.
echo.
pause
