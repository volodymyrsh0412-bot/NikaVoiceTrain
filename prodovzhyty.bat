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
set M_WAIT=Передаю записи на Kaggle і запускаю навчання, це до години. Вікно не закривайте.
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
set M_DONE=ГОТОВО. Навчання українського голосу запущено або вже йшло. Приблизно через 10 годин запустіть zabraty.bat.
:m_done
cd /d "%~dp0"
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
echo %KUSER%| findstr /r /x "[A-Za-z0-9_-][A-Za-z0-9_-]*" >nul
if errorlevel 1 set KUSER=
if defined KUSER goto kuserok
echo.
echo %M_KUSER2%
echo %M_KUSER3%
set /p KUSER=
echo %KUSER%| findstr /r /x "[A-Za-z0-9_-][A-Za-z0-9_-]*" >nul
if errorlevel 1 goto badkuser
:kuserok
>"%~dp0kaggle-user.txt" echo %KUSER%
gh variable set KAGGLE_USERNAME --repo %REPO% --body "%KUSER%"
echo %M_KUSERIS% %KUSER%
goto kuserdone
:badkuser
echo %M_KUSERBAD%
pause
exit /b
:kuserdone
rem Version 2: send the fixed files without a new 6-hour recording ([skip ci]), then send the earlier records to Kaggle.
set URL=https://github.com/%REPO%.git
if not exist .git (
  git init -q
  git remote add origin %URL%
  git fetch -q origin main
  git reset -q --soft origin/main
)
git rm --cached -q error.txt >nul 2>nul
git rm --cached -q kaggle-token.txt >nul 2>nul
git add -A
git commit -q -m "kaggle fix [skip ci]"
git branch -M main
git push -q origin main
if errorlevel 1 (
  echo.
  echo %M_PUSHERR%
  pause
  exit /b
)
set DRUN=
for /f %%i in ('gh run list --repo %REPO% --workflow data.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set DRUN=%%i
if not defined DRUN goto norun
set OLD=
for /f %%i in ('gh run list --repo %REPO% --workflow upload.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set OLD=%%i
timeout /t 5 /nobreak >nul
gh workflow run upload.yml --repo %REPO% -f run=%DRUN%
if not errorlevel 1 goto started
timeout /t 20 /nobreak >nul
gh workflow run upload.yml --repo %REPO% -f run=%DRUN%
if errorlevel 1 goto norun
:started
echo %M_WAIT%
set RID=
set N=0
:waitrun
timeout /t 5 /nobreak >nul
for /f %%i in ('gh run list --repo %REPO% --workflow upload.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set RID=%%i
if defined RID if not "%RID%"=="%OLD%" goto gotrun
set /a N+=1
if %N% GEQ 40 goto norun
goto waitrun
:norun
gh run list --repo %REPO% > "%~dp0error.txt" 2>&1
clip < "%~dp0error.txt"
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
  gh run view %RID% --repo %REPO% --log-failed > "%~dp0error.txt" 2>&1
  clip < "%~dp0error.txt"
  powershell -c "[console]::beep(400,800)"
  echo.
  echo %M_FAIL1%
  echo %M_FAIL2%
  pause
  exit /b
)
powershell -c "[console]::beep(800,500)"
echo.
echo %M_DONE%
pause
