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
set M_WAIT=Шукаю український голос на GitHub і на Kaggle. Це від 2 до 20 хвилин. Навчання англійського голосу при цьому не зупиняється.
set M_NORUNINFO=Збірка не з'явилася. Збираю відомості для Claude.
set M_NORUN1=ЗБІРКА НЕ ЗАПУСТИЛАСЯ. Відомості скопійовано.
set M_NORUN2=Напишіть Claude і натисніть Control V, щоб вставити їх.
set M_FAIL1=ЗБІРКА НЕ ВДАЛАСЯ. Текст помилки вже скопійовано.
set M_FAIL2=Напишіть Claude і натисніть Control V, щоб вставити його.
set M_REPO=Репозиторій:
set M_KUSER=Введіть ваше ім'я користувача на Kaggle, як у профілі, латиницею, і натисніть Enter:
set M_NOTOKEN=Немає файла kaggle-token.txt поруч із цим файлом. Напишіть Claude.
set M_DONE=Готово. Звіт golosy\ZVIT-uk.txt відкрито і скопійовано. Якщо голос знайдено, він у папці golosy\uk.
set M_PUSH=Додаю в репозиторій програму пошуку. Навчання це не чіпає.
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
set LOG=%~dp0rescue-log.txt
echo --- push --- > "%LOG%"
git add .github/workflows/rescue.yml tools/rescue_voice.sh tools/rozklasty.ps1 zabraty.bat zabraty-ukr.bat >> "%LOG%" 2>&1
git diff --cached --quiet
if errorlevel 1 (
  echo %M_PUSH%
  git commit -m "Rescue voice [skip ci]" >> "%LOG%" 2>&1
)
git push origin HEAD:main >> "%LOG%" 2>&1
if errorlevel 1 (
  git pull --rebase origin main >> "%LOG%" 2>&1
  git push origin HEAD:main >> "%LOG%" 2>&1
)
set OLD=
for /f %%i in ('gh run list --repo %REPO% --workflow rescue.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set OLD=%%i
echo %M_WAIT%
rem GitHub needs some time to see a new workflow file, so try again for up to 3 minutes.
set T=0
:dispatch
echo --- dispatch %T% --- >> "%LOG%"
gh workflow run rescue.yml --repo %REPO% --ref main -f voice=uk >> "%LOG%" 2>&1
if not errorlevel 1 goto dispatched
set /a T+=1
if %T% GEQ 18 goto norun
timeout /t 10 /nobreak >nul
goto dispatch
:dispatched
set RID=
set N=0
:waitrun
timeout /t 5 /nobreak >nul
for /f %%i in ('gh run list --repo %REPO% --workflow rescue.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set RID=%%i
if defined RID if not "%RID%"=="%OLD%" goto gotrun
set /a N+=1
if %N% GEQ 40 goto norun
goto waitrun
:norun
copy /y "%LOG%" "%~dp0error.txt" >nul
echo --- git status --- >> "%~dp0error.txt"
git status -sb >> "%~dp0error.txt" 2>&1
git log --oneline -3 >> "%~dp0error.txt" 2>&1
echo --- workflows --- >> "%~dp0error.txt"
gh workflow list --repo %REPO% --all >> "%~dp0error.txt" 2>&1
echo --- remote file --- >> "%~dp0error.txt"
gh api repos/%REPO%/contents/.github/workflows/rescue.yml --jq .path >> "%~dp0error.txt" 2>&1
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
  timeout /t 10 /nobreak >nul
  goto gotrun
)
rem The voices fetched before in the old way (golosy\out) go to their own folders first.
if exist "%~dp0golosy\out" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\rozklasty.ps1" -New "%~dp0golosy\out" -Golosy "%~dp0golosy" -Move
if exist "%~dp0vryatovano-tmp" rmdir /s /q "%~dp0vryatovano-tmp"
gh run download %RID% --repo %REPO% -n vryatovano -D "%~dp0vryatovano-tmp"
if not exist "%~dp0golosy" mkdir "%~dp0golosy"
set P=%~dp0golosy\ZVIT-uk.txt
if exist "%~dp0vryatovano-tmp\ZVIT.txt" (
  copy /y "%~dp0vryatovano-tmp\ZVIT.txt" "%P%" >nul
) else (
  gh run view %RID% --repo %REPO% --log > "%P%" 2>&1
)
if exist "%~dp0vryatovano-tmp\uk\nika-uk.onnx" (
  if not exist "%~dp0golosy\uk" mkdir "%~dp0golosy\uk"
  copy /y "%~dp0vryatovano-tmp\uk\*.*" "%~dp0golosy\uk\" >nul
)
rmdir /s /q "%~dp0vryatovano-tmp" >nul 2>nul
clip < "%P%"
powershell -c "[console]::beep(800,500)"
type "%P%"
echo.
echo %M_DONE%
start notepad "%P%"
explorer "%~dp0golosy"
pause
