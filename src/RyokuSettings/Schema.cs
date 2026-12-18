using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;

namespace Ryoku.Settings
{
    sealed class Opt { public string V, T; public Opt(string v, string t) { V = v; T = t; } }
    sealed class Btn { public string T; public Action Run; public Btn(string t, Action run) { T = t; Run = run; } }

    /// one row of a page: switch, slider, seg, combo, text, action, custom
    sealed class Row
    {
        public string Type, Key, Label, Desc, Unit, Build;
        public int Min, Max, Height;
        public Func<List<Opt>> Options;
        public Func<IEnumerable<string>> Items;
        public List<Btn> Buttons;
    }
    sealed class Section { public string Title; public List<Row> Rows; public Section(string t, params Row[] rows) { Title = t; Rows = rows.ToList(); } }
    sealed class PageDef
    {
        public string Id, Jp, Title, Desc, Custom;
        public List<Section> Sections = new List<Section>();
        public string[] ResetKeys = new string[0];
    }
    sealed class Group { public string N, Name; public string[] Pages; }

    partial class MainWindow
    {
        const string WsKanji = "一二三四五六七八九";

        static Row Switch(string key, string label, string desc = null) => new Row { Type = "switch", Key = key, Label = label, Desc = desc };
        static Row Slider(string key, string label, int min, int max, string unit, string desc = null) => new Row { Type = "slider", Key = key, Label = label, Min = min, Max = max, Unit = unit, Desc = desc };
        static Row Seg(string key, string label, string desc, params Opt[] opts) => new Row { Type = "seg", Key = key, Label = label, Desc = desc, Options = () => opts.ToList() };
        static Row Combo(string key, string label, string desc, Func<IEnumerable<string>> items) => new Row { Type = "combo", Key = key, Label = label, Desc = desc, Items = items };
        static Row Custom(string build, string label) => new Row { Type = "custom", Build = build, Label = label };
        static Row TextArea(string key, string label, string desc, int height = 300) => new Row { Type = "text", Key = key, Label = label, Desc = desc, Height = height };
        static Opt O(string v, string t) => new Opt(v, t);

        Dictionary<string, PageDef> Pages;
        List<string> PageOrder;
        List<Group> Groups;
        readonly Dictionary<string, string> GroupOf = new Dictionary<string, string>();
        readonly Dictionary<string, string> LabelOf = new Dictionary<string, string> { ["bar.screens"] = "Мониторы / Бар на экранах" };

        List<string> _fonts, _monoFonts;
        List<string> Fonts => _fonts ?? (_fonts = new System.Drawing.Text.InstalledFontCollection().Families.Select(f => f.Name).Distinct().OrderBy(n => n, StringComparer.CurrentCultureIgnoreCase).ToList());
        List<string> MonoFonts => _monoFonts ?? (_monoFonts = Fonts.Where(f => System.Text.RegularExpressions.Regex.IsMatch(f, "Mono|Code|Consol|Courier|Cascadia|Nerd|Terminal|Fira|Iosevka|Hack")).ToList());

        void BuildSchema()
        {
            var p = new List<PageDef>();
            PageDef Page(string id, string jp, string title, string desc, string custom = null, params Section[] secs)
            {
                var d = new PageDef { Id = id, Jp = jp, Title = title, Desc = desc, Custom = custom, Sections = secs.ToList() };
                p.Add(d); return d;
            }

            Page("overview", "横顔", "Обзор", "Досье машины, текущая палитра и всё, из чего собран rice.", "overview");
            Page("apps", "導入", "Программы", "Всё, что нужно rice и что ставит установщик. Стоит - точка горит; нет - одна кнопка. Ставится через winget, права администратора спросят один раз.", "apps");
            Page("wallpapers", "壁紙", "Обои", "Коллекция Blapples и твои обои. Клик - обои на рабочий стол и новая палитра для всего rice, как Super+W в Ryoku.", "wallpapers");

            Page("colors", "色彩", "Цвета", "ryomat собирает палитру из обоев, как matugen в Ryoku, и раскрашивает ей бар, рамки, терминал, промпт, nvim и саму Windows.", null,
                new Section("Источник", Custom("source", "Источник палитры обои картинка цвет фирменная")),
                new Section("Схема",
                    Seg("ryomat.type", "Тип схемы", "ryoku - фирменная «бумага и тушь»: почти чёрный фон, кость, один акцент. Остальные - варианты Material 3.",
                        O("ryoku", "ryoku"), O("tonal-spot", "tonal"), O("vivid", "vivid"), O("fidelity", "fidelity"), O("monochrome", "mono")),
                    Seg("ryomat.mode", "Режим", null, O("dark", "тёмный"), O("light", "светлый"))),
                new Section("Палитра", Custom("swatches", "Палитра цвета")),
                new Section("Windows",
                    Switch("ryomat.accent", "Акцент Windows из обоев", "Пуск, панель задач, Параметры, PowerToys и выделение в проводнике меняют цвет вместе с обоями."),
                    Switch("ryomat.titleBars", "Акцент на заголовках окон", "У Ryoku акцент только на рамке и печати, поэтому по умолчанию выключено."),
                    Seg("ryomat.cmdpal", "Command Palette", "Фон палитры команд PowerToys.", O("accent", "акцент"), O("image", "обои"), O("off", "не трогать"))));

            Page("wm", "合成", "Окна", "GlazeWM: отступы, рамки, прозрачность и поведение тайлинга. Применяется сразу, без перезапуска.", null,
                new Section("Отступы",
                    Slider("wm.gapInner", "Между окнами", 0, 40, "px"),
                    Slider("wm.gapOuter", "По краям экрана", 0, 60, "px"),
                    Slider("wm.gapTop", "Сверху", 0, 100, "px", "Считается от низа бара. Если окна залезают под бар - увеличь.")),
                new Section("Вид",
                    Switch("wm.borders", "Рамка окон", "Активное окно - цветом акцента, остальные - едва заметной линией."),
                    Seg("wm.corners", "Углы окон", null, O("square", "острые"), O("small_rounded", "чуть"), O("rounded", "круглые")),
                    Switch("wm.hideTitleBars", "Скрыть заголовки окон", "Убирает системную полосу заголовка у обычных окон.")),
                new Section("Прозрачность",
                    Switch("wm.fadeInactive", "Приглушать неактивные окна"),
                    Slider("wm.inactiveOpacity", "Непрозрачность неактивных", 50, 100, "%")),
                new Section("Поведение",
                    Switch("wm.focusFollowsCursor", "Фокус следует за курсором", "Окно под мышью становится активным без клика.")));

            Page("rules", "規則", "Правила окон", "Какие приложения GlazeWM открывает плавающими, а какие не трогает совсем. Игры для этого не нужны: у них свой список.", null,
                new Section("Всегда плавающие", TextArea("rules.float", "Плавающие окна", "Одно имя процесса на строку, .exe можно не писать. Окно открывается по центру поверх остальных, его можно таскать.", 130)),
                new Section("Не трогать", TextArea("rules.ignore", "Игнорировать", "GlazeWM не тайлит такие окна, не рисует им рамку и не делает прозрачными - как с играми.", 130)),
                new Section("Сейчас открыто", Custom("openwindows", "Открытые окна процессы плавающее не трогать")));

            Page("bar", "帯", "Бар", "YASB: остров сверху с печатью 力, воркспейсами кандзи и часами. YASB сам перечитывает конфиг.", null,
                new Section("Размер",
                    Slider("bar.height", "Высота", 26, 60, "px"),
                    Slider("bar.marginTop", "Отступ сверху", 0, 40, "px"),
                    Slider("bar.marginSide", "Отступы по бокам", 0, 80, "px"),
                    Slider("bar.opacity", "Непрозрачность фона", 40, 100, "%")),
                new Section("Часы",
                    Switch("bar.clock24", "24-часовой формат"),
                    Switch("bar.seconds", "Показывать секунды")),
                new Section("Модули",
                    Switch("bar.media", "Музыка", "Что играет сейчас; прячется, когда ничего не играет."),
                    Switch("bar.cpu", "Процессор"),
                    Switch("bar.memory", "Память"),
                    Switch("bar.weather", "Погода", "Open-Meteo по твоему местоположению."),
                    Switch("bar.zapret", "zapret", "Состояние zapret: клик - включить или выключить (спросит права администратора), правый клик - страница zapret, средний - стратегия."),
                    Switch("bar.vpn", "VPN", "Состояние Hiddify: клик - окно с серверами, правый клик - сам Hiddify. Виден, когда Hiddify установлен."),
                    Seg("bar.weatherUnits", "Единицы погоды", null, O("metric", "°C"), O("imperial", "°F"))),
                new Section("Шрифты",
                    Combo("fonts.ui", "Шрифт бара", null, () => Fonts),
                    Combo("fonts.display", "Акцентный шрифт", "Заголовки в календаре и карточке погоды.", () => Fonts)));

            Page("terminal", "端末", "Терминал", "Windows Terminal и PowerShell. Схема Ryoku приходит через fragment, твой settings.json терминала не трогается.", null,
                new Section("Шрифт",
                    Combo("terminal.font", "Шрифт", "Нужен Nerd Font, иначе иконки в промпте будут квадратиками.", () => MonoFonts),
                    Slider("terminal.fontSize", "Размер", 8, 24, "pt")),
                new Section("Окно",
                    Slider("terminal.opacity", "Непрозрачность", 40, 100, "%"),
                    Slider("terminal.padding", "Поля", 0, 40, "px"),
                    Seg("terminal.cursor", "Курсор", null, O("bar", "черта"), O("filledBox", "блок"), O("underscore", "подчерк"), O("vintage", "винтаж"))),
                new Section("Оболочка",
                    Switch("shell.greeting", "Приветствие fastfetch", "Логотип 力 и сведения о системе в каждом новом окне PowerShell.")));

            Page("windows", "窓", "Windows", "Системные настройки, которые ставит установщик. Всё здесь - для текущего пользователя.", null,
                new Section("Оформление",
                    Switch("win.dark", "Тёмная тема", "Приложения и системные элементы."),
                    Switch("win.transparency", "Эффекты прозрачности")),
                new Section("Панель задач",
                    Switch("win.taskbar", "Автоскрытие панели задач", "Бар YASB заменяет её сверху. При сохранении проводник перезапустится."),
                    Switch("agent.quietTaskbar", "Не выдвигать при уведомлениях", "Панель появляется, только когда подводишь мышь к нижнему краю или жмёшь Win. Мигающие кнопки Discord, Telegram и Steam её больше не вытаскивают. Работает вместе с автоскрытием; делает фоновый помощник Ryoku Agent.")),
                new Section("Ввод",
                    Switch("agent.doubleSpace", "Точка двойным пробелом", "Как на Mac: два пробела подряд после буквы или цифры превращаются в «. ». Зажатый пробел и третий пробел - обычные. Не срабатывает в играх, в полноэкранных окнах и в программах из списка ниже."),
                    TextArea("agent.doubleSpaceExclude", "Не ставить точку в", "Имя процесса на строку, .exe можно не писать: терминалы и редакторы кода, где два пробела нужны как есть.", 150)),
                new Section("Консоль",
                    Switch("win.console", "Windows Terminal по умолчанию", "cmd и PowerShell открываются вкладками Windows Terminal.")),
                new Section("Системный шрифт",
                    new Row
                    {
                        Type = "action", Label = "Space Grotesk вместо Segoe UI",
                        Desc = "Через FontSubstitutes. Нужны права администратора и перезаход. Части Windows 11 на Segoe UI Variable (Пуск, Параметры) не меняются.",
                        Buttons = new List<Btn>
                        {
                            new Btn("Включить", () => StartElevated(R.P("system-font.ps1"), $"-State \"{R.State}\"", "Системный шрифт: выйди и зайди снова")),
                            new Btn("Вернуть", () => StartElevated(R.P("system-font.ps1"), $"-Revert -State \"{R.State}\"", "Segoe UI вернётся после перезахода")),
                        }
                    }));

            var wsRows = new List<Row>();
            for (int i = 1; i <= 9; i++)
                wsRows.Add(new Row
                {
                    Type = "seg", Key = $"workspaces.{i}", Label = $"Воркспейс {WsKanji[i - 1]}  {i}",
                    Options = () => new[] { O("-1", "авто") }.Concat(Monitors.Select(m => O(m.Index.ToString(), $"экран {m.Index + 1}"))).ToList()
                });
            var mon = Page("monitors", "画面", "Мониторы", "На каких экранах висит бар и какие воркспейсы живут на каком мониторе. Номера экранов - как у GlazeWM, слева направо.", null,
                new Section("Экраны", Custom("screens", "Экраны мониторы бар на экране")),
                new Section("Воркспейсы", wsRows.ToArray()));
            mon.ResetKeys = new[] { "bar.screens" };

            Page("startup", "起動", "Автозапуск", "Что поднимается при входе в Windows. Фоновые помощники живут в Планировщике заданий и перезапускаются сами.", null,
                new Section("При входе",
                    Switch("auto.glazewm", "GlazeWM", "Тайлинг и бар YASB. Ярлык в «Автозагрузке», а не ключ Run: из Run Windows его не запускает."),
                    Switch("auto.wallpaper", "Следить за обоями", "Перекрашивать всё при смене обоев Windows или Wallpaper Engine."),
                    Switch("auto.gamemode", "Игровой режим", "Ставит горячие клавиши GlazeWM на паузу, пока игра на переднем плане.")),
                new Section("Программы", Custom("startupApps", "Программы при входе автозапуск автозагрузка Windows Terminal PowerShell pwsh терминал Hiddify Discord AyuGram Steam Riot Chrome добавить программу")));

            Page("network", "接続", "Сеть", "VPN - Hiddify: подписки, серверы и маршруты в нём, на баре его состояние. Обход замедления YouTube и Discord - на странице zapret.", null,
                new Section("VPN", Custom("vpn", "VPN Hiddify серверы бар окно")));

            Page("zapret", "迂回", "zapret", "Flowseal/zapret-discord-youtube - обход замедления YouTube и Discord, служба Windows. Стратегии работают по-разному у разных провайдеров: автоподбор проверяет, что реально открывается у тебя.", null,
                new Section("Служба", Custom("zapret", "zapret служба состояние включить выключить запустить остановить вкл выкл")),
                new Section("Стратегия",
                    Custom("zapretTune", "Подобрать стратегию автоматически автоподбор определить"),
                    Combo("zapret.strategy", "Стратегия", "Или выбери вручную. Не открывается YouTube или Discord - попробуй другую. Сохранение спросит права администратора.", () => Zapret.Strategies)),
                new Section("Версия", Custom("zapretVersion", "Версия zapret обновить обновление проверить")),
                new Section("Автоматически",
                    Switch("zapret.autoUpdate", "Обновлять zapret", "При входе и раз в день: вышла новая версия Flowseal - ставится сама. Свои списки (*-user.txt), режим ipset и игровой фильтр остаются."),
                    Switch("zapret.autoStrategy", "Подбирать стратегию", "Там же проверяет YouTube и Discord через текущую стратегию. Перестали открываться - подбирает новую сама. Задача «Ryoku zapret» от SYSTEM, сохранение спросит права администратора один раз.")));

            Page("games", "遊戯", "Игры", "Окна игр GlazeWM не трогает: без тайлинга, рамок и прозрачности, а игровой режим отключает хоткеи.", null,
                new Section("Свой список", TextArea("games.text", "games.txt", "Одно имя процесса на строку, без .exe. Строка «!Имя» убирает ложное срабатывание.")),
                new Section("Автопоиск", Custom("games", "Найдено автоматически Steam Riot Epic пересканировать")));

            Page("explorer", "探索", "Проводник", "Тема Ryoku для мода Windhawk «Windows 11 File Explorer Styler»: чёрная бумага, волосяные рамки, акцент под поиском.", null,
                new Section("Windhawk", Custom("windhawk", "Windhawk тема проводника записать сбросить")));

            Page("about", "謝辞", "О rice", "Ryoku for Windows - порт Ryoku с Linux.", "about");

            Pages = p.ToDictionary(x => x.Id);
            PageOrder = p.Select(x => x.Id).ToList();
            Groups = new List<Group>
            {
                new Group { N = "01", Name = "Overview", Pages = new[] { "overview", "apps" } },
                new Group { N = "02", Name = "Look", Pages = new[] { "wallpapers", "colors", "wm", "rules", "bar", "terminal" } },
                new Group { N = "03", Name = "System", Pages = new[] { "windows", "monitors", "startup", "network", "zapret" } },
                new Group { N = "04", Name = "Extend", Pages = new[] { "games", "explorer" } },
                new Group { N = "", Name = "", Pages = new[] { "about" } },
            };
            foreach (var g in Groups) foreach (var id in g.Pages) GroupOf[id] = g.Name;
            foreach (var pg in p) foreach (var s in pg.Sections) foreach (var r in s.Rows) if (r.Key != null) LabelOf[r.Key] = $"{pg.Title} / {r.Label}";
        }
    }
}
