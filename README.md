# ssssDeMoNssss_HOMEASSISTANT_voice

Локальный голосовой помощник для Home Assistant. Home Assistant OS работает на отдельном компьютере (BTC-T37), а распознавание речи, озвучка и языковая модель работают на мощном сервере с видеокартами NVIDIA.

> Проект создан с помощью **Claude (Anthropic)**: схема, два скрипта, инструкции и этот README. Настройку и проверку на реальном оборудовании выполнял владелец проекта.

## Схема

```
Микрофон и колонка (USB-звуковая карта + JBL по кабелю AUX)
        │
        ▼
BTC-T37: Home Assistant OS  (192.168.1.154, http://homeassistant.local)
   ├─ приложение Assist Satellite   слово активации «Alexa»
   ├─ интеграции: Wyoming, Ollama, Yandex.Station, Tools for Assist
   └─ ассистент AVRORA (русский)
        │ домашняя сеть
        ▼
Сервер: Ryzen 9 5950X + 2 × RTX 3070 8 ГБ, Ubuntu 26.04 + Docker  (192.168.1.77)
   ├─ Whisper  — речь в текст        порт 10300  (карта 1)
   ├─ Piper    — озвучка ответов     порт 10200  (CPU)
   └─ Ollama   — qwen3:4b            порт 11434  (карта 1)

Карта 0 сервера остаётся за другими проектами (Telegram-бот со Stable Diffusion).
```

Дополнительно: iPhone запускает Assist через приложение Home Assistant, SearXNG на другой машине сети нужен для поиска в интернете.

## Состояние проекта

| Часть | Состояние |
|---|---|
| Home Assistant OS на BTC-T37 | Установлена, работает |
| Сервер голоса (Whisper, Piper, Ollama) | Установлен скриптом, службы отвечают |
| Перенос голоса и Ollama на вторую видеокарту | Выполнен, Ollama на `100% GPU`, модель `qwen3:4b` |
| Ассистент AVRORA (русский, faster-whisper, piper irina) | Создан |
| Assist Satellite (USB-звук), слово активации «Alexa» | Установлен, устройство добавлено |
| Ответы агента Ollama | Была ошибка нехватки контекста (15032 > 8192), исправление описано ниже; результат не подтверждён |
| Tools for Assist (интернет-инструменты) | Установлена, поиск не настроен |
| SearXNG | Работает на другой машине, адрес не подключён |
| Яндекс Дом | Интеграция Yandex.Station найдена, вход не выполнен |
| Команда на iPhone и двойное касание | Не завершены |
| Своё слово «Привет Клод» | Отложено, используется «Alexa» |

## Файлы

- `sDeMoNs_HA_install_in_Ubuntu26.sh` — интерактивный установщик сервера голоса: проверка системы, драйвер NVIDIA, Docker, NVIDIA Container Toolkit, настройки, Whisper и Piper, Ollama, проверка, подсказки.
- `sDeMoNs_HA_gpu2_patch.sh` — переносит Whisper и Ollama на вторую видеокарту, ставит `qwen3:4b`, держит модель в памяти. Откат: `bash sDeMoNs_HA_gpu2_patch.sh rollback`.

Оба запускаются на сервере **без `sudo`**. Настройки и данные лежат в `~/sdemons-voice/`.

## Порядок установки

1. **BTC-T37.** Загрузить с Ubuntu или Xubuntu Live (режим UEFI, Secure Boot выключен), в программе «Диски» записать на внутренний диск образ `haos_generic-x86-64-18.4.img.xz`. **Диск будет стёрт.** Выключить, вынуть флешку, включить, открыть `http://homeassistant.local`.
2. **Сервер.** `bash sDeMoNs_HA_install_in_Ubuntu26.sh`, пункт `a`.
3. **Сервер.** `bash sDeMoNs_HA_gpu2_patch.sh`.
4. **Home Assistant, голос.** Настройки → Устройства и службы → Добавить интеграцию → **Wyoming Protocol**: `192.168.1.77:10300` (Whisper) и `192.168.1.77:10200` (Piper). Затем Голосовые ассистенты → создать **AVRORA**: русский, faster-whisper, piper (irina).
5. **Ollama.** Интеграция **Ollama**, адрес `http://192.168.1.77:11434`, модель `qwen3:4b-instruct` или `qwen3:4b`.
6. **USB-звук.** Приложение **Assist Satellite** (репозиторий `https://github.com/OHF-Voice/apps`): выбрать аудиовход и аудиовыход, сохранить. Добавить найденное устройство ESPHome и выбрать ассистента AVRORA и слово «Alexa».
7. **iPhone.** См. ниже.

## Настройка агента Ollama

Настройки → Устройства и службы → Ollama → настройки агента:

| Параметр | Значение |
|---|---|
| Device control | включено |
| Home Assistant | **выключено** (права администратора: может менять автоматизации, скрипты, интеграции) |
| Context window | `8192`, при ошибке `exceeds the available context size` поднять до `16384` |
| Max history | `10` |
| Keep alive | `-1` |
| Think before responding | выключено |

Инструкции для агента:

```
Ты голосовой ассистент умного дома, тебя зовут Клод.
Всегда отвечай только на русском языке.
Отвечай коротко, одним-двумя предложениями, простым текстом без списков, значков и эмодзи.
Управляй только теми устройствами, которые тебе доступны.
Если не понял команду или не знаешь ответа, честно скажи об этом и не придумывай.
```

В ассистенте AVRORA включить «Предпочитать локальную обработку команд». Устройства открываются в Голосовые ассистенты → Доступ к объектам; чем больше их открыто, тем больше расходуется контекст.

После изменения проверить на сервере:

```bash
sudo docker exec sdemons-ollama ollama ps   # PROCESSOR должен быть 100% GPU
nvidia-smi
```

## Слово активации

Сейчас используется английское **«Alexa»** из готовых моделей Assist Satellite. Обучение русской модели («Привет Клод») возможно сторонним [openwakeword-trainer](https://github.com/egerevandrey1-rgb/openwakeword-trainer) (около 26 ГБ места и порядка 2 часов на GPU), качество заранее не гарантировано, поэтому пока отложено.

## iPhone

1. Установить приложение Home Assistant, войти на сервер в той же Wi-Fi сети, разрешить микрофон.
2. «Команды» → новая команда → найти действия приложения Home Assistant → **Assist in app** (не «Выполнить действие» / `assist_satellite.*`, это серверные действия).
3. Выбрать ассистента AVRORA, дать команде имя.
4. Двойное касание: Настройки → Универсальный доступ → Касание → Касание задней панели → Двойное касание → эта команда.

В браузере по HTTP микрофон блокируется, поэтому голос с телефона работает через приложение.

## Интернет для агента (Tools for Assist)

Интеграция устанавливается через Marketplace (бывший HACS, встроен с версии 2026.11).

- Включить Wikipedia, Weather Forecast, Basic Utilities.
- Google Places, Google Routes, YouTube и Home Control API не включать.
- **Web Search Provider:** выбрать **SearXNG** и указать адрес вашей машины. В `settings.yml` SearXNG должен быть разрешён JSON:

```yaml
search:
  formats:
    - html
    - json
```

Проверка с любого компьютера сети:

```bash
curl "http://АДРЕС:ПОРТ/search?q=test&format=json"
```

Поисковые запросы уходят в интернет, то есть эта часть уже не полностью локальная. Каждый включённый инструмент занимает часть контекста.

## Яндекс Дом

Интеграция [Yandex.Station](https://github.com/AlexxIT/YandexStation) (в Marketplace первая из двух, **не** «Intents»): Настройки → Marketplace → Yandex.Station → Install → перезагрузка → Добавить интеграцию → вход по QR-коду.

Чтобы появились устройства умного дома, их перечисляют в `configuration.yaml` с точными названиями из «Дома с Алисой»:

```yaml
yandex_station:
  include:
    - Люстра
    - Розетка на кухне
```

Ограничения: управление этими устройствами только через облако Яндекса; события (нажатие кнопки, датчик движения) не поддерживаются.

## Безопасность

- Закрепите в роутере IP сервера (`192.168.1.77`) и Home Assistant (`192.168.1.154`).
- Не пробрасывайте порты 10200, 10300, 11434 и 8123 в интернет. Ollama не имеет пароля.
- Пароли и токены (Home Assistant, Яндекс) не отправляйте в чаты. Если пароль уже был отправлен, смените его.
- У Ollama на сервере открыт сетевой порт: при включении файрвола разрешайте `11434` только для адреса Home Assistant.

## Ограничения и неизвестное

- Bluetooth-колонка (JBL) напрямую в HAOS не настроена; используется кабель AUX через USB-звуковую карту.
- Assist Satellite показал на скрине около 50% CPU процессора BTC-T37; стоит перепроверить под нагрузкой.
- `qwen3:4b` слабее старших моделей, особенно в русском языке и в управлении устройствами.
- Внешний вид настроек Home Assistant и iOS 27 меняется между версиями; названия кнопок могут отличаться.

## Ссылки

- [Home Assistant: Generic x86-64](https://www.home-assistant.io/installation/generic-x86-64/)
- [Assist на устройствах Apple](https://www.home-assistant.io/voice_control/apple/)
- [Действия приложения Home Assistant в «Командах»](https://companion.home-assistant.io/docs/integrations/siri-shortcuts/)
- [Tools for Assist](https://github.com/skye-harris/llm_intents)
- [Yandex.Station](https://github.com/AlexxIT/YandexStation)
- [linuxserver/faster-whisper](https://github.com/linuxserver/docker-faster-whisper)
- [Wyoming Piper](https://github.com/OHF-Voice/wyoming-piper)
- [Ollama в Docker](https://docs.ollama.com/docker)
