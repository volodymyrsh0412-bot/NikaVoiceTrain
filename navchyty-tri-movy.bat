@echo off
chcp 65001 >nul
set M_GITINST=Встановлюю Git. Зачекайте.
set M_GITDONE=Git встановлено. Закрийте це вікно і запустіть файл ще раз.
set M_GHINST=Встановлюю програму входу в GitHub. Зачекайте.
set M_RERUN=Закрийте це вікно і запустіть файл ще раз.
set M_LOGIN1=ВХІД В GITHUB. Зараз буде 3 дії:
set M_LOGIN2=1. Натисніть Enter тут.
set M_LOGIN3=2. У браузері натисніть Control V, потім Enter. Код вже скопійовано.
set M_LOGIN4=3. Якщо є кнопка Authorize, натисніть її.
set M_SCOPE=Потрібен додатковий дозвіл. Зробіть так само: Enter тут, у браузері Control V, Enter, Authorize.
set M_MYREPO=Мій репозиторій:
set M_PUSHERR=ПОМИЛКА. Скопіюйте весь текст з вікна і надішліть Claude.
set M_NOTFULL=Цей файл треба запускати з повної папки navchannya-holosiv-1, де є й інші файли. Нічого не надіслано.
set M_WAIT=Запускаю на Kaggle навчання одного голосу на три мови, це кілька хвилин. Вікно не закривайте.
set M_NORUNINFO=Збірка не з'явилася. Збираю відомості для Claude.
set M_NORUN1=ЗБІРКА НЕ ЗАПУСТИЛАСЯ. Відомості скопійовано.
set M_NORUN2=Напишіть Claude і натисніть Control V, щоб вставити їх.
set M_FAIL1=ЗБІРКА НЕ ВДАЛАСЯ. Текст помилки вже скопійовано.
set M_FAIL2=Напишіть Claude і натисніть Control V, щоб вставити його.
set M_REPO=Репозиторій:
set M_KUSER=Введіть ваше ім'я користувача на Kaggle, як у профілі, латиницею, і натисніть Enter:
set M_NOTOKEN=Немає файла kaggle-token.txt поруч із цим файлом. Напишіть Claude.
set M_KUSER2=Ім'я користувача Kaggle збережено неправильно.
set M_KUSER3=Введіть ваше ім'я на Kaggle латиницею, як в адресі вашого профілю kaggle.com/ІМ'Я, і натисніть Enter:
set M_KUSERIS=Ім'я Kaggle:
set M_KUSERBAD=Ім'я має бути лише з латинських букв, цифр, дефіса або підкреслення. Запустіть файл ще раз.
set M_SAVED=Текст помилки записано у файл error.txt у цій папці і скопійовано. Надішліть цей файл Claude.
set M_DONE=ГОТОВО. Навчання одного голосу на три мови запущено. Приблизно через 11 годин запустіть zabraty.bat, голос буде в папці golosy\multi.
:m_done
cd /d "%~dp0"
rem Version 4: everything goes to navchannya-log.txt; on any failure it is copied to error.txt in this folder.
set "LOG=%~dp0navchannya-log.txt"
echo ===== %date% %time% navchyty-tri-movy.bat, version 10 >> "%LOG%"
set GH=%ProgramFiles%\GitHub CLI\gh.exe
set "PATH=%ProgramFiles%\GitHub CLI;%PATH%"

where git >nul 2>nul
if errorlevel 1 (
  echo %M_GITINST%
  winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements
  echo %M_GITDONE%
  pause
  exit /b
)

if not exist "%GH%" (
  echo %M_GHINST%
  winget install --id GitHub.cli -e --accept-package-agreements --accept-source-agreements
)
if not exist "%GH%" (
  echo %M_RERUN%
  pause
  exit /b
)

gh auth status >nul 2>nul
if errorlevel 1 (
  echo.
  echo %M_LOGIN1%
  echo %M_LOGIN2%
  echo %M_LOGIN3%
  echo %M_LOGIN4%
  echo.
  gh auth login --hostname github.com --git-protocol https --web --clipboard
)
gh auth status 2>&1 | find "workflow" >nul
if errorlevel 1 (
  echo.
  echo %M_SCOPE%
  gh auth refresh -h github.com -s workflow --clipboard
)
gh auth setup-git

for /f "delims=" %%a in ('git config --global user.name 2^>nul') do set GN=%%a
if not defined GN git config --global user.name "Volodymyr Shubynets"
for /f "delims=" %%a in ('git config --global user.email 2^>nul') do set GE=%%a
if not defined GE git config --global user.email "volodymyrsh0412@gmail.com"

for /f %%a in ('gh api user --jq .login') do set OWNER=%%a
set REPO=%OWNER%/NikaVoiceTrain
echo %M_REPO% https://github.com/%REPO%
rem Version 3: the Kaggle name must be letters, digits, _ or -; a wrong one is asked again.
set KUSER=
if exist "%~dp0kaggle-user.txt" set /p KUSER=<"%~dp0kaggle-user.txt"
powershell -NoProfile -Command "if ('%KUSER%'.Trim() -match '^[A-Za-z0-9_-]+$') { exit 0 } else { exit 1 }"
if errorlevel 1 set KUSER=
if defined KUSER goto kuserok
echo.
echo %M_KUSER2%
echo %M_KUSER3%
set /p KUSER=
set "KUSER=%KUSER: =%"
powershell -NoProfile -Command "if ('%KUSER%' -match '^[A-Za-z0-9_-]+$') { exit 0 } else { exit 1 }"
if errorlevel 1 goto badkuser
:kuserok
>"%~dp0kaggle-user.txt" echo %KUSER%
echo name: %KUSER% >> "%LOG%"
gh variable set KAGGLE_USERNAME --repo %REPO% --body "%KUSER%" >> "%LOG%" 2>&1
echo %M_KUSERIS% %KUSER%
goto kuserdone
:badkuser
echo bad name: [%KUSER%] >> "%LOG%"
echo %M_KUSERBAD%
call :savelog
pause
exit /b
:kuserdone
rem Version 10: send the new files without a new 6-hour recording ([skip ci]), then start the training of one voice for three languages.
rem Version 11: run only from the full folder, otherwise GitHub would lose the other files.
if not exist "%~dp0.github\workflows\fetch.yml" (
  echo %M_NOTFULL%
  pause
  exit /b
)
set URL=https://github.com/%REPO%.git
if not exist .git (
  git init -q >> "%LOG%" 2>&1
  git remote add origin %URL% >> "%LOG%" 2>&1
  git fetch -q origin main >> "%LOG%" 2>&1
  git reset -q --soft origin/main >> "%LOG%" 2>&1
)
git rm --cached -q error.txt >nul 2>nul
git rm --cached -q kaggle-token.txt >nul 2>nul
git rm --cached -q navchannya-log.txt >nul 2>nul
git add -A >> "%LOG%" 2>&1
git commit -q -m "one voice for three languages [skip ci]" >> "%LOG%" 2>&1
git branch -M main >> "%LOG%" 2>&1
git remote set-url origin %URL% >> "%LOG%" 2>&1
git push -u origin main --force >> "%LOG%" 2>&1
if errorlevel 1 (
  echo.
  echo %M_PUSHERR%
  call :savelog
  pause
  exit /b
)
set OLD=
for /f %%i in ('gh run list --repo %REPO% --workflow multi.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set OLD=%%i
rem A new workflow file needs a few seconds before GitHub knows it: up to 3 minutes of tries.
set T=0
:dispatch
timeout /t 10 /nobreak >nul
gh workflow run multi.yml --repo %REPO% >> "%LOG%" 2>&1
if not errorlevel 1 goto started
set /a T+=1
if %T% GEQ 18 goto norun
goto dispatch
:started
echo %M_WAIT%
set RID=
set N=0
:waitrun
timeout /t 5 /nobreak >nul
for /f %%i in ('gh run list --repo %REPO% --workflow multi.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set RID=%%i
if defined RID if not "%RID%"=="%OLD%" goto gotrun
set /a N+=1
if %N% GEQ 40 goto norun
goto waitrun
:norun
echo the run did not start >> "%LOG%"
gh run list --repo %REPO% >> "%LOG%" 2>&1
gh workflow list --repo %REPO% >> "%LOG%" 2>&1
call :savelog
powershell -c "[console]::beep(400,800)"
echo.
echo %M_NORUN1%
echo %M_NORUN2%
pause
exit /b
:gotrun
gh run watch %RID% --repo %REPO% >nul 2>nul
set ST=
for /f %%s in ('gh run view %RID% --repo %REPO% --json status --jq .status 2^>nul') do set ST=%%s
if not "%ST%"=="completed" (
  timeout /t 20 /nobreak >nul
  goto gotrun
)
set CONC=
for /f %%c in ('gh run view %RID% --repo %REPO% --json conclusion --jq .conclusion 2^>nul') do set CONC=%%c
if not "%CONC%"=="success" (
  gh run view %RID% --repo %REPO% --log-failed >> "%LOG%" 2>&1
  call :savelog
  powershell -c "[console]::beep(400,800)"
  echo.
  echo %M_FAIL1%
  echo %M_FAIL2%
  pause
  exit /b
)
gh run view %RID% --repo %REPO% --log >> "%LOG%" 2>&1
powershell -c "[console]::beep(800,500)"
echo.
echo %M_DONE%
pause
exit /b

:savelog
copy /y "%LOG%" "%~dp0error.txt" >nul
clip < "%~dp0error.txt"
echo %M_SAVED%
goto :eof
