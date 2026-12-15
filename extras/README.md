# extras

Не часть райса: отдельные штуки для этого ПК, которые удобно держать рядом. `install.ps1` их не трогает.

- **sunshine-vdd/** — стриминг через Sunshine на виртуальный дисплей (Virtual Display Driver включается
  только на время сессии Moonlight) + DualShock 4 через ViGEmBus. Один раз от администратора:
  `.\extras\sunshine-vdd\setup.ps1` — копирует `vdd-*.ps1` в `C:\Program Files\VDD-Sunshine`,
  `vdd_settings.xml` в `C:\VirtualDisplayDriver` и прописывает `global_prep_cmd` в `sunshine.conf`.
  После правки скриптов здесь — запустить `setup.ps1` снова. Пути в `setup.ps1` под этот ПК.
- **mouse-test.html** — тест мыши в браузере (частота опроса, пропуски, джиттер).
