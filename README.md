# 力 Ryoku for Windows

Порт стиля [Ryoku](https://github.com/ryoku-dev/ryoku) на Windows 11: «бумага и тушь» —
тёплый костяной текст на чёрном, один красный акцент («солнце»), плоские поверхности,
волосяные рамки в 1px, острые углы у окон.

| Ryoku (Linux)            | Здесь (Windows)                          |
|--------------------------|------------------------------------------|
| Hyprland / niri          | **GlazeWM 3** — тайлинг, gaps 12/18, рамка 2px, rounding 0, неактивные окна 94% |
| Quickshell bar «Orpheus» | **YASB** — остров сверху, печать 力, воркспейсы кандзи 一二三…, часы по центру |
| matugen                  | **ryomat** — свой генератор схемы из обоев: Material 3 роли + «бумага и тушь» + ANSI 16 |
| ryogami                  | **wallpaper-engine.ps1** — следит за Wallpaper Engine и перекрашивает всё при смене обоев |
| системные цвета          | **акцент Windows** из обоев: Пуск, таскбар, Параметры, PowerToys Run / Command Palette, проводник |
| kitty                    | **Windows Terminal** — схема `Ryoku` (через fragment, settings.json не трогается) |
| fish + starship          | **PowerShell + starship** — промпт `力` |
| fastfetch                | **fastfetch** с логотипом 力 |
| nvim (LazyVim)           | **NvLight** — тема `ryoku` из тех же цветов, обновляется в открытых nvim на лету |
| Fraunces / Space Grotesk / SpaceMono NF | те же шрифты; по желанию — системный шрифт ([system-font.ps1](system-font.ps1)) |

## Установка

Двойной клик по **install.cmd** — или из PowerShell:

```powershell
cd <папка ryoku-win>
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Start
```

Работает и на только что установленной Windows 11: достаточно скопировать папку `ryoku-win` и запустить.
Что делает (повторный запуск безопасен: готовое пропускается):

1. **Проверки** — Windows 11, интернет; снимает пометку «скачано из интернета» с файлов папки;
   политика выполнения CurrentUser → RemoteSigned (для профилей). Если winget нет — ставит его
   (App Installer из релиза microsoft/winget-cli).
2. **Программы** — все разом в отдельном окне администратора (**один** запрос UAC):
   - GlazeWM, YASB, starship, fastfetch, Windows Terminal, PowerShell 7, Git;
   - PowerToys и Windhawk; Neovim + ripgrep, fd, lazygit, Node LTS, MinGW gcc (собирает парсеры treesitter,
     ставится `CC=gcc`) и 7-Zip (им Mason распаковывает `.gz`);
   - **Google Chrome, Steam, Hiddify, MSI Afterburner, Discord, AyuGram, Riot Client + League of Legends (RU)**,
     VC++ runtime. Discord и AyuGram ставятся без прав администратора, в профиль пользователя; AyuGram получает ярлык в «Пуске».
     Если winget не справился (у Chrome такое бывает из-за хеша), берётся установщик с сайта производителя;
   - **[zapret](https://github.com/Flowseal/zapret-discord-youtube)** — последний релиз в `C:\zapret`
     и служба `zapret` со стратегией `general`: запускается вместе с Windows. Это то же, что
     `service.bat` → *Install Service*, только без меню.
3. **Шрифты** — Space Grotesk, Fraunces, SpaceMono Nerd Font, Noto Sans JP (кандзи в баре); сразу доступны, без перезахода.
   Ставятся и для всех пользователей ([lib/fonts-machine.ps1](lib/fonts-machine.ps1), UAC): YASB (Qt) не видит шрифты «только для меня».
4. **Система** — тёмная тема, прозрачность, автоскрытие таскбара, Windows Terminal — консоль по умолчанию.
   Исходные значения — в `%LOCALAPPDATA%\Ryoku\install-backup.json`, откат: `.\install.ps1 -RestoreSystem`.
5. **Профили PowerShell** — starship (+ fastfetch).
6. **NvLight** — клонируется в `%LOCALAPPDATA%\nvim`, если там пусто (свой конфиг не трогается), `theme = "ryoku"`, плагины.
7. **Конфиги** — ryomat рендерит все шаблоны; тема проводника в Windhawk, если мод уже стоит.
8. **Автозапуск** — GlazeWM при входе (ярлык в папке «Автозагрузка»: из ключа реестра `Run` Windows его
   молча не запускает — у glazewm.exe в манифесте `uiAccess`), игровой режим, Ryoku Agent (точка двойным пробелом,
   панель задач не выдвигается при уведомлениях).

Лог — `%LOCALAPPDATA%\Ryoku\install.log`.

| Флаг | |
|---|---|
| `-Start` | запустить GlazeWM в конце |
| `-Wallpaper <файл>` | обои + палитра из них |
| `-WallpaperEngine` | палитра из Wallpaper Engine и слежение за ним |
| `-SystemFont` | ещё и системный шрифт Space Grotesk (UAC, потом перезайти) |
| `-Skip chrome,steam,...` | не ставить эти программы: `chrome`, `steam`, `hiddify`, `docker`, `qbit`, `riot`, `zapret`, `powertoys`, `windhawk`, `vcredist`… |
| `-Riot <игра>` | какую игру Riot ставить: `LeagueOfLegends.RU` (по умолчанию), `LeagueOfLegends.EUW`, `Valorant.EU`… |
| `-ZapretStrategy <имя>` | стратегия zapret: `general` (по умолчанию), `"general (ALT2)"`…; `auto` — подобрать самому (2–3 мин, не вышло — `general`); `none` — только скачать |
| `-ZapretDir <папка>` | куда ставить zapret (без пробелов и кириллицы), по умолчанию `C:\zapret` |
| `-NoApps` / `-NoExtras` / `-NoNvim` / `-NoDesktopApps` | без программ вообще / без PowerToys и Windhawk / без Neovim / без Chrome, Steam, Hiddify, Docker, Riot, zapret, qBittorrent |
| `-NoFonts`, `-NoSystem`, `-KeepTaskbar` | без шрифтов / без системных настроек / таскбар не скрывать |
| `-NoGreeting`, `-NoAutostart` | без fastfetch при старте шелла / без автозапуска |
| `-Only glazewm,yasb,fonts` | поставить только это (ключи как у `-Skip`, плюс `fonts`, `nvlight`, `zapret`, `qbit`) и ничего больше не трогать — так ставит страница «Программы» в Ryoku Settings |
| `-RestoreSystem` | вернуть системные настройки и акцент, ничего не ставя |

Вручную останется только: мод *File Explorer Styler* в Windhawk (у Windhawk нет API для установки модов),
Wallpaper Engine (платный, из Steam), вход в Steam / Riot / Chrome и ссылка на подписку в Hiddify.

### С установочной флешки — само при первом входе

```powershell
.\usb.ps1 F:          # F: — флешка с установщиком Windows (sources\install.wim)
.\usb.ps1 F: -Remove  # убрать обратно
```

Кладёт rice в `F:\sources\$OEM$` — установщик Windows сам копирует эту папку на новую систему
(без файла ответов): `C:\rice\ryoku-win` + ярлык в общей «Автозагрузке». При первом входе
[lib/firstrun.ps1](lib/firstrun.ps1) ждёт интернет (подключи Wi-Fi — дальше само), один раз просит права
администратора и запускает `install.ps1 -Start -ZapretStrategy auto` с твоими текущими обоями и палитрой: стратегия zapret подбирается под провайдера новой машины (ничего не подошло — `general`). После этого ярлык
удаляется. Запасной путь — `SetupComplete.cmd`; плюс обычная копия в `F:\rice` для ручного `install.cmd`.
С этой машины не переносятся бэкапы, логи, исходный акцент Windows и найденные игры.
Поменял что-то в rice — запусти `.\usb.ps1 F:` ещё раз.

**zapret.** Стратегии работают по-разному у разных провайдеров. Если YouTube/Discord не открываются —
Ryoku Settings → zapret → **Подобрать** (или `.\modules\zapret\zapret.ps1 tune`), см. [zapret — подбор и обновления](#zapret--подбор-стратегии-и-обновления).
Вручную: `.\install.ps1 -ZapretStrategy "general (ALT2)"` или `C:\zapret\service.bat` (там же удаление и игровой фильтр).
Антивирус может удалить WinDivert — тогда добавь `C:\zapret` в его исключения сам и запусти установщик ещё раз.
Vanguard (античит LoL/Valorant) иногда не стартует, пока работает WinDivert: `sc stop zapret` перед игрой.

## Ryoku Settings — меню настроек

Аналог Ryoku Hub (`Super + ,`): **Alt+,**, пункт «Ryoku Settings» в меню печати 力 на баре или в «Пуске».
**RyokuSettings.exe** — окно на C# / WPF в той же «бумаге и туши» и в цветах текущих обоев. Слева разделы
с номерами групп и кандзи, сверху поиск по всем настройкам (Ctrl+K). Правки копятся в черновике:
**Сохранить** (Ctrl+S) применяет, **Отменить** сбрасывает несохранённое, **По умолчанию** возвращает заводские
значения страницы, **Изменения** показывает, что будет записано.

| Раздел | Что настраивается | Куда пишется |
|---|---|---|
| 01 Обзор 横顔 | досье машины, текущие обои и палитра, состояние GlazeWM / YASB / помощников / zapret | — |
| 01 Программы 導入 | всё, что ставит установщик ([lib/packages.json](lib/packages.json)), по группам (основа rice, дополнения, Neovim, программы, шрифты, NvLight, zapret, qBittorrent): что стоит, а что нет; «Установить», «Установить основу», «Всё недостающее» | `install.ps1 -Only …` |
| 02 Обои 壁紙 | галерея: коллекция [Blapples](https://blapples.github.io/wallpapers/) (307 обоев, новые / старые / А–Я, «Наугад») и твои обои из `Pictures\Wallpapers`; клик — скачать, поставить обоями и перекрасить rice (webp конвертируется в png) | `Pictures\Wallpapers\Blapples`, ryomat |
| 02 Правила окон 規則 | «всегда плавающие» и «не трогать» — по имени процесса; список открытых окон с кнопками «Плавающее» / «Не трогать» | `settings.json` → GlazeWM `window_rules` |
| 02 Цвета 色彩 | палитра из обоев, картинки, цвета или фирменная; тип схемы, режим; акцент Windows, Command Palette | `ryomat.json`, `%LOCALAPPDATA%\Ryoku\colors.json` |
| 02 Окна 合成 | отступы, рамки, углы, скрытие заголовков, прозрачность неактивных, фокус за курсором | `settings.json` → GlazeWM |
| 02 Бар 帯 | высота, отступы, прозрачность, часы 24ч/секунды, модули (в т.ч. zapret и VPN), единицы погоды, шрифты | `settings.json` → YASB |
| 02 Терминал 端末 | шрифт, размер, прозрачность, поля, курсор, приветствие fastfetch | `settings.json` → WT fragment, профили |
| 03 Windows 窓 | тёмная тема, прозрачность, автоскрытие панели задач, **панель не выдвигается при уведомлениях**, **точка двойным пробелом** и где её не ставить, WT по умолчанию, системный шрифт | реестр (HKCU), `settings.json` → Ryoku Agent |
| 03 Мониторы 画面 | экраны (имя, разрешение, где какие воркспейсы); бар вкл/выкл на каждом; привязка воркспейсов 一…九 к мониторам | `settings.json` → YASB `screens`, GlazeWM `bind_to_monitor` |
| 03 Автозапуск 起動 | GlazeWM, слежение за обоями, игровой режим; **программы при входе**: Windows Terminal, PowerShell 7 / 5.1, Hiddify, Discord, AyuGram, Steam, Riot Client, Chrome (те, что стоят), другие записи автозагрузки и «Добавить…» — любой .exe, .ps1, .bat или ярлык | «Автозагрузка», Планировщик, `HKCU\…\Run` + флаг вкл/выкл как в Диспетчере задач |
| 03 Сеть 接続 | VPN (Hiddify): состояние, открыть Hiddify, окно серверов | `modules\vpn\vpn.ps1` |
| 03 zapret 迂回 | **переключатель вкл/выкл** (выкл: служба остановлена и не запускается с Windows); **подбор стратегии автоматически**, стратегия вручную; версия, проверка и обновление; автоматика: обновлять сам, подбирать стратегию сам | `modules\zapret\zapret.ps1`, служба `zapret`, задача «Ryoku zapret» (UAC) |
| 04 Игры 遊戯 | `games.txt`, пересканирование | `games.txt` |
| 04 Проводник 探索 | тема Windhawk: записать / сбросить | Windhawk (UAC) |

`settings.json` хранит только то, что отличается от [lib/settings-defaults.json](lib/settings-defaults.json).
Шаблоны берут значения как `{{settings.wm.gapInner}}`, `{{settings.bar.height}}` — их можно использовать и в своих.
Применение идёт в фоне (лог — `%LOCALAPPDATA%\Ryoku\settings-apply.log`, кнопка LOG вверху), ошибки окна — `%LOCALAPPDATA%\Ryoku\settings-errors.log`.

**Из чего сделано.** C# / WPF под **.NET Framework 4.8** — он входит в Windows 10/11, поэтому exe (~190 КБ) работает на чистой
системе без установки чего-либо. Открывается меньше чем за секунду: реестр, задачи Планировщика, службы и автозапуск
читаются напрямую (параллельно с загрузкой окна), сведения о машине и мониторах — в фоне. Тяжёлую работу делают те же
скрипты, что и установщик: `ryomat.ps1`, `install.ps1 -Only`, `modules\zapret\zapret.ps1` — окно запускает их в фоне.
Исходники — [src/RyokuSettings](src/RyokuSettings), сборка — `.\build.ps1` (нужен .NET SDK, только на той машине, где собираешь:
`winget install Microsoft.DotNet.SDK.10`). `RYOKU_TRACE=1` пишет время запуска по шагам в `%LOCALAPPDATA%\Ryoku\settings-trace.log`.

## zapret — подбор стратегии и обновления

[modules/zapret/zapret.ps1](modules/zapret/zapret.ps1) — то же, что кнопки на странице **zapret** в Ryoku Settings. Что меняет службу,
само спрашивает права администратора.

```powershell
.\modules\zapret\zapret.ps1 tune                       # подобрать стратегию и поставить её службой
.\modules\zapret\zapret.ps1 update                     # поставить новую версию Flowseal, если вышла
.\modules\zapret\zapret.ps1 check                      # только узнать последнюю версию (без UAC)
.\modules\zapret\zapret.ps1 schedule -Update -Strategy # автоматика; без флагов — выключить
.\modules\zapret\zapret.ps1 off                        # выключить: остановить и не запускать с Windows
.\modules\zapret\zapret.ps1 on                         # включить обратно
.\modules\zapret\zapret.ps1 status
```

- **Вкл/выкл**: переключатель в строке «zapret» в Ryoku Settings, виджет на баре или `on` / `off`. Выключенный zapret
  остаётся выключенным: обновление, подбор, смена стратегии и повторный `install.ps1` его не включают, только переключатель.
- **Бар**: `● ZAPRET`, когда работает, `○ ZAPRET`, когда выключен; клик — включить/выключить (UAC), правый клик —
  страница zapret, средний — имя стратегии. Состояние читает [modules/zapret/zapret-bar.vbs](modules/zapret/zapret-bar.vbs) раз в 3 с,
  без прав администратора. Виден, когда служба zapret создана; выключается в Ryoku Settings → Бар → zapret.

- **Подбор**: останавливает службу, проверяет сайты без zapret, затем по очереди запускает `winws` с каждой
  `general*.bat` и проверяет адреса из `C:\zapret\utils\targets.txt` (YouTube, Discord, Google, Cloudflare;
  можно дописать свои). Проверка — GET первых 64 КБ через `curl` дважды (TLS как договорится и TLS 1.2): так
  ловится и блокировка «зависает после 16–20 КБ», которую HEAD не видит. Побеждает стратегия с наибольшим числом
  прошедших проверок, при равенстве — текущая, потом самая быстрая. Если без zapret и так всё открывается
  (включён VPN) или ни одна стратегия не лучше — служба остаётся как была. 2–3 минуты.
- **Обновление**: скачивает последний релиз, переносит свои `lists\*-user.txt`, флаги `utils\*.enabled`
  (игровой фильтр) и режим ipset, подменяет папку целиком (старые стратегии не остаются) и пересоздаёт службу
  с той же стратегией. Её нет в новом релизе — подбирает заново. Сбой — возвращает старую версию.
- **Автоматика**: задача «Ryoku zapret» (от SYSTEM, через 2 мин после входа и раз в день в 13:00, только при сети;
  скрипты для SYSTEM-задачи копируются в `C:\Program Files\Ryoku\`, доступный на запись только администратору).
  `-Update` — ставит новую версию; `-Strategy` — проверяет текущую стратегию на работающей службе (без остановки)
  и подбирает новую, только если она стала проходить меньше проверок, чем при подборе. Выключенную
  или остановленную вручную службу (`sc stop zapret`) не трогает.
- Ход и результат — `%LOCALAPPDATA%\Ryoku\zapret\state.json` (страница zapret показывает его), лог — `%LOCALAPPDATA%\Ryoku\zapret\zapret.log`.

## Ryoku Agent — двойной пробел и тихая панель задач

`RyokuAgent.exe` (~40 КБ, C# на .NET Framework 4.8) — фоновый помощник без окна и без прав администратора,
задача «Ryoku Agent» при входе. Обе функции включаются в Ryoku Settings → Windows и меняются на лету.

- **Точка двойным пробелом**, как на Mac: буква или цифра, затем два пробела подряд (за 0,8 с) → `. `.
  Зажатый пробел и третий пробел — обычные; после запятой и других знаков не срабатывает. Работает в любой раскладке
  (б, ю, ж на русской — тоже буквы). Не срабатывает в играх (`games.txt` и найденные автоматически), в полноэкранных
  окнах и в программах из списка «Не ставить точку в» (по умолчанию терминалы и редакторы кода).
- **Панель задач не выдвигается при уведомлениях.** Мигающая кнопка (новое сообщение в Discord / Telegram, Steam)
  вытаскивает автоскрытую панель и держит её, пока не откроешь приложение; переключатель Windows «Показывать мигание»
  этого не отменяет. Помощник прячет окно панели целиком и показывает его, когда мышь у нижнего края, нажат Win
  или открыт Пуск / поиск / трей. Только вместе с автоскрытием. Выключил функцию или помощника — панель возвращается.

```powershell
. .\lib\autostart.ps1; Start-RyokuAgent     # зарегистрировать задачу и запустить (это делает install.ps1)
. .\lib\autostart.ps1; Stop-RyokuAgent      # остановить (панель задач возвращается); -Unregister - убрать задачу
```

Лог — `%LOCALAPPDATA%\Ryoku\agent.log`.

## Ryoku VPN — виджет для Hiddify

[modules/vpn/vpn.ps1](modules/vpn/vpn.ps1) — продолжение [Hiddify](https://github.com/hiddify/hiddify-app), а не свой клиент: подключение,
подписки, TUN / системный прокси, маршруты и распределение по серверам делает Hiddify. Ryoku только показывает его
состояние на баре и даёт мини-окно с серверами. Своих ядер, прокси и TUN больше нет.

```powershell
.\modules\vpn\vpn.ps1 install     # один раз (уже делает install.ps1): агент при входе, без UAC; заодно убирает старый Ryoku Xray
.\modules\vpn\vpn.ps1             # мини-окно (или клик по виджету)
.\modules\vpn\vpn.ps1 open        # сам Hiddify; ещё ping, exit, status
.\modules\vpn\vpn.ps1 uninstall   # убрать агента
```

- **Бар**: `● TUN` / `● PROXY`, когда Hiddify подключён, `○ VPN`, когда нет; клик — мини-окно, правый клик — Hiddify,
  средний — имя сервера. Виден, когда Hiddify установлен; выключается в Ryoku Settings → Бар → VPN.
- **Окно**: серверы активного профиля Hiddify (клик — переключиться, Hiddify делает это на лету, «Авто · мин. пинг»
  и «Баланс» — его же группы), «ПИНГ» — URL-тест всех, кнопка «Открыть Hiddify». Esc или клик мимо — закрыть.
- Как это работает: агент (задача «Ryoku VPN», обычные права) раз в 2 с читает Clash API Hiddify. Адрес и секрет берёт
  из `%APPDATA%\Hiddify\hiddify\data\current-config.json` (или `%ProgramData%\Hiddify\AdminBgService\core\work\data\current-config.json` в TUN-режиме).
  Состояние для бара и журнал — `%LOCALAPPDATA%\Ryoku\vpn`.

## qBittorrent — торренты в Docker

[modules/qbit/qbit.ps1](modules/qbit/qbit.ps1) поднимает qBittorrent (образ `lscr.io/linuxserver/qbittorrent`) через `docker compose`.
Шаблон — [modules/qbit/docker-compose.yml](modules/qbit/docker-compose.yml). `install` копирует его в
`%USERPROFILE%\Project\downlader\qbit`, а загрузки сохраняются в `D:\downloded` (в контейнере это `/downloads`).
Настройки и список торрентов лежат рядом с compose, в `config\`.

```powershell
.\modules\qbit\qbit.ps1 up         # запустить: сначала Docker Desktop, если он не запущен, потом docker compose up -d
.\modules\qbit\qbit.ps1 open       # веб-интерфейс http://localhost:8080 (логин admin)
.\modules\qbit\qbit.ps1 password   # временный пароль из лога, пока ты не задашь свой (Tools → Options → Web UI)
.\modules\qbit\qbit.ps1 down       # остановить; ещё status, restart, update (новый образ), logs, install
```

- Docker Desktop ставит `install.ps1` (ключ `docker`). Перед ним включается WSL 2, после этого нужна одна
  перезагрузка, потом `.\modules\qbit\qbit.ps1 up`. На чистой системе: `.\install.ps1 -Only docker,qbit`.
- Контейнер с `restart: unless-stopped` сам поднимается вместе с Docker Desktop. Чтобы торренты качались сразу
  после входа в Windows, включи в Docker Desktop: Settings → General → *Start Docker Desktop when you sign in*.
- Свою копию compose в папке проекта `install` не перезаписывает. Вернуть шаблон Ryoku: `.\modules\qbit\qbit.ps1 install -Force`
  (старая копия сохранится как `.bak`). Другие папки: `-Dir <папка проекта> -Downloads <папка загрузок>`
  (путь загрузок поменяй и в самом compose).

## ryomat — палитра из обоев (замена matugen)

[ryomat.ps1](ryomat.ps1) + движок [lib/Ryomat.cs](lib/Ryomat.cs) (C#, компилируется на лету, ~150 мс на картинку):

1. картинка → пиксели (у анимированных GIF — 4 кадра) → OKLab;
2. k-means на 14 кластеров → «зёрна» с оценкой как в Material (доля цвета + насыщенность), разнесённые по оттенку;
3. тональные палитры в OKLCH (тон = L\* как в Material) → роли Material 3 (`primary`, `on_surface`,
   `surface_container_high`…), токены Ryoku (`paper`, `ink`, `sun`…), ANSI 16 (сдвинуты к оттенку обоев),
   рампа акцента Windows;
4. рендер шаблонов из [ryomat.json](ryomat.json) + post-хуки (перезагрузка GlazeWM, nvim);
5. системные цвета: акцент Windows, Command Palette.

```powershell
.\ryomat.ps1 image "$HOME\Pictures\Wallpapers\forest.jpg"            # как `matugen image`
.\ryomat.ps1 image .\wall.png -SetWallpaper                           # + поставить обоями
.\ryomat.ps1 image .\wall.png -Index 1                                # взять второе зерно из списка
.\ryomat.ps1 image .\wall.png -Type vivid                             # ryoku | tonal-spot | vivid | fidelity | monochrome
.\ryomat.ps1 color '#7aa2f7' -Mode light                              # как `matugen color hex`
.\ryomat.ps1 signature                                                # фирменные чёрный/кость/красный
.\ryomat.ps1 show                                                     # показать текущую схему
.\ryomat.ps1 image .\wall.png -OutDir .\preview                       # только отрендерить, ничего не трогая
.\ryomat.ps1 restore-system                                           # вернуть исходный акцент Windows
```

Схема сохраняется в `%LOCALAPPDATA%\Ryoku\colors.json` (как `~/.cache/ryoku/colors.json` у Ryoku).

**Свои шаблоны.** Добавь запись в `ryomat.json` → `templates` (`input`, `output`, по желанию `post` и `requires`).
Синтаксис как у matugen:

| В шаблоне | Получится |
|---|---|
| `{{colors.primary.hex}}` / `{{colors.primary.default.hex}}` | `#97ccff` |
| `{{colors.sun.strip}}` | `1f91e7` |
| `{{colors.ink.rgb}}` | `197, 212, 226` |
| `{{colors.ink.rgba(0.26)}}` | `rgba(197, 212, 226, 0.26)` |
| `{{colors.sun.hexa(cc)}}` / `.argb` / `.abgr` / `.ansi` | `#1f91e7cc` / `#ff1f91e7` / `0xffe7911f` / `38;2;31;145;231` |
| `{{palettes.primary.40.hex}}` | тон 40 палитры primary (любой тон 0–100) |
| `{{sun}}`, `{{inkFaint_ansi}}`, `{{paper_rgb}}` | короткие токены Ryoku |

Готовый `%LOCALAPPDATA%\Ryoku\colors.css` с CSS-переменными можно подключать куда угодно
(Firefox userChrome, Vencord, Obsidian, Stylus).

Обои из Ryoku лежат в `ryoku/assets/wallpapers` в их репозитории (часть — чужие арты с wallhaven,
проверяй лицензии). Поддерживаются jpg/png/bmp/gif (webp — сначала конвертировать).

## Система: акцент, PowerToys, проводник, шрифты

- **Акцент Windows** = `sun` из обоев. Пишется в реестр (HKCU) и рассылается `WM_SETTINGCHANGE`, поэтому
  Пуск, таскбар, Параметры, переключатели, PowerToys Run и выделение в проводнике меняются сразу, без перезахода.
  Исходный акцент сохранён в `%LOCALAPPDATA%\Ryoku\system-backup.json`, возврат — `.\ryomat.ps1 restore-system`.
- **Command Palette** (PowerToys) переключена на «цвет акцента Windows», так что следует за обоями сама.
  Хочешь обои фоном палитры — в `ryomat.json` поставь `"cmdpal": "image"`.
- **Заголовки окон в цвет акцента** — `"accentOnTitleBars": true` в `ryomat.json` (по умолчанию выключено:
  у Ryoku акцент только на рамке и печати).
- **Проводник** — тема Ryoku для Windhawk-мода «Windows 11 File Explorer Styler»
  ([templates/windhawk-explorer-styler.json](templates/windhawk-explorer-styler.json), готовая — в
  `%LOCALAPPDATA%\Ryoku\windhawk-explorer-styler.json`): чёрная «бумага» с размытием на вкладках, адресной строке и панели команд,
  волосяные рамки, адресная строка и поиск как «клавиши», линия акцента под поиском, Space Grotesk во вкладках.
  Акцент берётся из `{ThemeResource SystemAccentColor}`, поэтому проводник меняет цвет вместе с обоями сам.
  Установка (один раз): Windhawk → «Обзор» → *File Explorer Styler* → «Установить» → «Принять риск и установить»,
  затем `.\windhawk-explorer.ps1` — запишет тему в настройки мода (спросит UAC, это HKLM) и мод перечитает их сам.
  После правки шаблона — снова `.\ryomat.ps1` и `.\windhawk-explorer.ps1`. Сбросить: `.\windhawk-explorer.ps1 -Reset`.
- **Шрифты**: Space Grotesk, Fraunces и SpaceMono Nerd Font стоят у текущего пользователя и для всех (`C:\Windows\Fonts`) — их используют бар,
  терминал, промпт и nvim. Системный шрифт Windows поменять нельзя штатно; [system-font.ps1](system-font.ps1)
  делает это известным приёмом FontSubstitutes (Segoe UI → Space Grotesk). Запускать **самому, от администратора**,
  потом перезайти. Действует на классический интерфейс (диалоги, меню, список файлов в проводнике);
  части Windows 11 на «Segoe UI Variable» (Пуск, Параметры) останутся прежними. Откат: `.\system-font.ps1 -Revert`.

## NvLight (Neovim)

[NvLight](https://github.com/Alt-Entros/NvLight) ставится в `%LOCALAPPDATA%\nvim`. Как только эта папка есть,
ryomat кладёт туда `colors\ryoku.lua` — тему из тех же цветов (редактор, treesitter, LSP, telescope,
nvim-tree, blink.cmp, which-key, дашборд, `:terminal`). Включить: `<leader>th` → `ryoku`
(или `theme = "ryoku"` в `lua/user.lua`). При смене обоев все открытые nvim с этой темой перекрашиваются на лету.

## Wallpaper Engine

[wallpaper-engine.ps1](wallpaper-engine.ps1) — аналог `ryogami` из Ryoku. Скрипт читает из
`config.json` Wallpaper Engine, какие обои стоят на мониторе, берёт их превью (у анимированных
gif смотрит несколько кадров) и перекрашивает бар, рамки окон, терминал, промпт и fastfetch.

```powershell
.\wallpaper-engine.ps1                  # палитра из текущих обоев (Monitor0)
.\wallpaper-engine.ps1 -Monitor 2       # взять цвета с другого монитора
.\wallpaper-engine.ps1 -List            # все установленные обои, * — текущие
.\wallpaper-engine.ps1 -Set 3459506773  # переключить по id из Workshop…
.\wallpaper-engine.ps1 -Set "Dark Queen"  # …или по части названия
.\wallpaper-engine.ps1 -Random          # случайные обои + новая палитра
.\wallpaper-engine.ps1 -Watch           # следить и перекрашивать при каждой смене
.\wallpaper-engine.ps1 -Autostart       # фоновый наблюдатель при входе в Windows
.\wallpaper-engine.ps1 -RemoveAutostart # убрать его
.\wallpaper-engine.ps1 -OutDir .\preview  # только предпросмотр, ничего не меняет
```

Или сразу при установке: `.\install.ps1 -WallpaperEngine`.

**Что считается «текущими обоями».** Пока Wallpaper Engine запущен — его обои (при смене на любом мониторе
побеждает последний изменённый, или фиксированный через `-Monitor N`). Когда WE закрыт — обычные обои Windows
(Параметры → Персонализация → Фон, включая слайд-шоу и «Windows: интересное»). Переключение между ними
тоже отслеживается: закрыл WE — палитра пересчиталась по обоям Windows.

Фоновые помощники («Ryoku Wallpaper» и «Ryoku Game Mode») живут в **Планировщике заданий**: стартуют при входе,
без окна, и перезапускаются сами, если упадут. Лог слежения — `%LOCALAPPDATA%\Ryoku\wallpaper-engine.log`.

Ограничения: если на мониторе стоит **плейлист**, WE не записывает, какая обоина идёт сейчас,
поэтому палитра берётся с первой обоины плейлиста. Web-обои без превью палитру не меняют.

## Игры (LoL и прочие)

Окна игр GlazeWM **не трогает**: без тайлинга, рамок и прозрачности. Игра определяется так:
- по exe из папок Steam (все библиотеки), Riot Games, Epic, EA, GOG, Xbox — ищутся автоматически;
- по [games.txt](games.txt): LoL, клиент Riot, Valorant, TFT, лаунчеры — сюда же дописывай свои;
- по классу окна движка (Unreal, Unity, SDL, Source, GLFW, Riot) — ловит игры, которых нет в списке.

**Игровой режим** ([modules/game-mode/game-mode.ps1](modules/game-mode/game-mode.ps1)): пока игра на переднем плане, все хоткеи
GlazeWM на паузе. В LoL Alt+Q/W/E/R — это self-cast, без паузы GlazeWM перехватывал бы их.
Свернул игру — хоткеи вернулись. Вручную: Alt+Shift+P.

```powershell
.\apply.ps1                                     # после правки games.txt или установки новых игр
.\modules\game-mode\game-mode.ps1 -Autostart    # (уже включено install.ps1)
.\modules\game-mode\game-mode.ps1 -RemoveAutostart
```

Если какой-то не-игре досталось по ошибке, добавь в games.txt строку `!ИмяПроцесса`.

## Клавиши (Alt = Super из Ryoku; Win+… в Windows почти всё занято)

| Клавиша | Действие |
|---|---|
| Alt+, | Ryoku Settings |
| Alt+Enter | Windows Terminal |
| Alt+E | Проводник |
| Alt+H/J/K/L или стрелки | фокус |
| Alt+Shift+H/J/K/L | переместить окно |
| Alt+1…9 / Alt+Shift+1…9 | воркспейс / перенести окно туда |
| Alt+Q | закрыть окно |
| Alt+F / Alt+T / Alt+Shift+Space | fullscreen / tiling / floating |
| Alt+V | сменить направление тайлинга |
| Alt+R | режим ресайза (HJKL, Esc — выход) |
| Alt+Shift+R / Alt+Shift+E | перезагрузить конфиг / выйти из GlazeWM |
| Alt+Shift+P | пауза WM |

## Репозиторий и сборка

Папка — git-репозиторий. В нём только исходники и то, что нужно для установки на чистую Windows:
готовые `RyokuSettings.exe` и `RyokuAgent.exe` лежат в корне и коммитятся (.NET SDK на целевой машине не нужен).
Всё состояние конкретной машины (логи, бэкапы, палитра, `games.detected.txt`, состояние VPN и zapret) живёт вне репозитория —
в `%LOCALAPPDATA%\Ryoku` ([lib/state.ps1](lib/state.ps1), переопределяется через `$env:RYOKU_STATE`; старый `cache\` переносится сам).

- `modules\` — опциональные модули со своими скриптами и шаблонами (`game-mode`, `qbit`, `vpn`, `zapret`).
- `lib\packages.json` — единый каталог программ для `install.ps1` и страницы «Программы» в `RyokuSettings.exe`.
- `extras\` — то, что к райсу не относится (Sunshine + виртуальный дисплей, тест мыши), см. [extras/README.md](extras/README.md).
- C# поменял — `.\build.ps1` (нужен .NET SDK: `winget install Microsoft.DotNet.SDK.10`), потом закоммить и исходники, и exe.
- Файлы хранятся байт в байт (`.gitattributes`: `* -text`): у `.ps1` с кириллицей должен остаться BOM, иначе
  Windows PowerShell 5.1 читает их неправильно.

## Куда пишутся файлы

- `%LOCALAPPDATA%\Ryoku\` — состояние этой машины (логи, бэкапы, `colors.json`, `colors.css`, `games.detected.txt`, `vpn\`, `zapret\`)
- `~\.glzr\glazewm\config.yaml`
- `~\.config\yasb\config.yaml`, `styles.css`
- `~\.config\starship.toml`, `~\.config\fastfetch\config.jsonc`
- `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\Ryoku\ryoku.json`
- `%LOCALAPPDATA%\nvim\colors\ryoku.lua` (если стоит NvLight / любой конфиг nvim)
- акцент Windows (HKCU), настройки Command Palette (бэкап `settings.json.bak-ryoku` рядом)
- блок `# >>> ryoku >>>` в профилях PowerShell
- `%USERPROFILE%\Project\downlader\qbit\docker-compose.yml` (+ `config\`), загрузки — `D:\downloded`

Старые конфиги сохраняются рядом как `*.bak-<дата>` (хранятся 3 последних). Править нужно `templates\`, затем `.\ryomat.ps1`
(или `.\apply.ps1` — короткий вызов того же самого).

## Если что-то не так

- **Окна залезают под бар** — в `templates\glazewm.yaml` поставь `outer_gap.top: '64px'`.
- **Кандзи в воркспейсах не видно** — в `templates\yasb-config.yaml` замени `{display_name}` на `{name}`.
- **Иконки квадратиками** — YASB не видит шрифты, стоящие только у пользователя: `.\lib\fonts-machine.ps1` (UAC), потом `yasbc stop` и `yasbc start`.
- **Нижний таскбар Windows** — Параметры → Персонализация → Панель задач → «Автоматически скрывать».
