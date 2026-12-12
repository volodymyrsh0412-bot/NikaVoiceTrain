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
set M_WAIT=Файли завантажено. GitHub начитує записи трьома голосами, це кілька годин, до шести. Не закривайте вікно: наприкінці він сам запустить навчання на Kaggle.
set M_NORUNINFO=Збірка не з'явилася. Збираю відомості для Claude.
set M_NORUN1=ЗБІРКА НЕ ЗАПУСТИЛАСЯ. Відомості скопійовано.
set M_NORUN2=Напишіть Claude і натисніть Control V, щоб вставити їх.
set M_FAIL1=ЗБІРКА НЕ ВДАЛАСЯ. Текст помилки вже скопійовано.
set M_FAIL2=Напишіть Claude і натисніть Control V, щоб вставити його.
set M_REPO=Репозиторій:
set M_KUSER=Введіть ваше ім'я користувача на Kaggle, як у профілі, латиницею, і натисніть Enter:
set M_NOTOKEN=Немає файла kaggle-token.txt поруч із цим файлом. Напишіть Claude.
set M_DONE=ГОТОВО. Записи зроблено і навчання українського голосу запущено на Kaggle. Воно триває близько 10 годин. Потім запустіть zabraty.bat.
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
set URL=https://github.com/%REPO%.git
echo %M_MYREPO% https://github.com/%REPO%
gh repo create %REPO% --public >nul 2>nul
if not exist "%~dp0kaggle-token.txt" (
  echo %M_NOTOKEN%
  pause
  exit /b
)
set KUSER=
if exist "%~dp0kaggle-user.txt" set /p KUSER=<"%~dp0kaggle-user.txt"
if not defined KUSER (
  echo.
  echo %M_KUSER%
  set /p KUSER=
)
if not defined KUSER goto nouser
>"%~dp0kaggle-user.txt" echo %KUSER%
gh secret set KAGGLE_API_TOKEN --repo %REPO% < "%~dp0kaggle-token.txt"
gh variable set KAGGLE_USERNAME --repo %REPO% --body "%KUSER%"
goto haveuser
:nouser
echo %M_KUSER%
pause
exit /b
:haveuser
if not exist .git git init
git rm --cached -q error.txt >nul 2>nul
git rm --cached -q kaggle-token.txt >nul 2>nul
git add -A
git commit -m "voice training"
git branch -M main
git remote remove origin >nul 2>nul
git remote add origin %URL%
git push -u origin main --force
if errorlevel 1 (
  echo.
  echo %M_PUSHERR%
  pause
  exit /b
)
echo.
echo %M_WAIT%
for /f %%s in ('git rev-parse HEAD') do set SHA=%%s
set RID=
set N=0
:waitrun
for /f %%i in ('gh run list --repo %REPO% --commit %SHA% --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set RID=%%i
if defined RID goto gotrun
set /a N+=1
if %N% GEQ 30 goto norun
timeout /t 5 /nobreak >nul
goto waitrun
:norun
echo %M_NORUNINFO%> "%~dp0error.txt"
gh workflow list --repo %REPO% >> "%~dp0error.txt" 2>&1
gh run list --repo %REPO% >> "%~dp0error.txt" 2>&1
git ls-files .github >> "%~dp0error.txt" 2>&1
git log --oneline -3 >> "%~dp0error.txt" 2>&1
clip < "%~dp0error.txt"
powershell -c "[console]::beep(400,800)"
echo.
echo %M_NORUN1%
echo %M_NORUN2%
pause
exit /b
:gotrun
rem Version 16: the watch of gh may stop early (the network, a long step); then wait more until the build is completed.
gh run watch %RID% --repo %REPO% >nul 2>nul
set ST=
for /f %%s in ('gh run view %RID% --repo %REPO% --json status --jq .status 2^>nul') do set ST=%%s
if not "%ST%"=="completed" (
  timeout /t 30 /nobreak >nul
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
