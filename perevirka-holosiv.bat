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
set M_WAIT=Дивлюся на Kaggle, що з навчанням. Це 1-3 хвилини. Навчання при цьому не зупиняється.
set M_NORUNINFO=Збірка не з'явилася. Збираю відомості для Claude.
set M_NORUN1=ЗБІРКА НЕ ЗАПУСТИЛАСЯ. Відомості скопійовано.
set M_NORUN2=Напишіть Claude і натисніть Control V, щоб вставити їх.
set M_FAIL1=ЗБІРКА НЕ ВДАЛАСЯ. Текст помилки вже скопійовано.
set M_FAIL2=Напишіть Claude і натисніть Control V, щоб вставити його.
set M_REPO=Репозиторій:
set M_KUSER=Введіть ваше ім'я користувача на Kaggle, як у профілі, латиницею, і натисніть Enter:
set M_NOTOKEN=Немає файла kaggle-token.txt поруч із цим файлом. Напишіть Claude.
set M_DONE=Готово. Файл golosy\PEREVIRKA.txt відкрито, його текст скопійовано. Можна вставити Claude.
set M_PUSH=Додаю в репозиторій програму перевірки. Навчання це не чіпає.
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
git add .github/workflows/check.yml tools/kaggle_check.sh perevirka-holosiv.bat >nul 2>nul
git diff --cached --quiet
if errorlevel 1 (
  echo %M_PUSH%
  git commit -m "Check training [skip ci]" >nul
  git push origin HEAD:main > "%~dp0error.txt" 2>&1
  if errorlevel 1 (
    git pull --rebase origin main >> "%~dp0error.txt" 2>&1
    git push origin HEAD:main >> "%~dp0error.txt" 2>&1
  )
)
set OLD=
for /f %%i in ('gh run list --repo %REPO% --workflow check.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set OLD=%%i
gh workflow run check.yml --repo %REPO%
if errorlevel 1 goto norun
echo %M_WAIT%
set RID=
set N=0
:waitrun
timeout /t 5 /nobreak >nul
for /f %%i in ('gh run list --repo %REPO% --workflow check.yml --limit 1 --json databaseId --jq ".[0].databaseId" 2^>nul') do set RID=%%i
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
  timeout /t 10 /nobreak >nul
  goto gotrun
)
if exist "%~dp0perevirka-tmp" rmdir /s /q "%~dp0perevirka-tmp"
gh run download %RID% --repo %REPO% -n perevirka -D "%~dp0perevirka-tmp"
if not exist "%~dp0golosy" mkdir "%~dp0golosy"
set P=%~dp0golosy\PEREVIRKA.txt
if exist "%~dp0perevirka-tmp\PEREVIRKA.txt" (
  copy /y "%~dp0perevirka-tmp\PEREVIRKA.txt" "%P%" >nul
) else (
  gh run view %RID% --repo %REPO% --log > "%P%" 2>&1
)
echo.>> "%P%"
echo ЗАПУСКИ НА GITHUB, останні 15:>> "%P%"
gh run list --repo %REPO% --limit 15 >> "%P%" 2>&1
rmdir /s /q "%~dp0perevirka-tmp" >nul 2>nul
clip < "%P%"
powershell -c "[console]::beep(800,500)"
type "%P%"
echo.
echo %M_DONE%
start notepad "%P%"
pause
