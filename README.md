# ssssDeMoNssss_HOMEASSISTANT_voice

Локальный голосовой помощник для Home Assistant: Home Assistant OS на одном компьютере, распознавание речи и ИИ на отдельном сервере с видеокартами NVIDIA.

> Проект создан с помощью **Claude (Anthropic)**: схема, интерактивный установочный скрипт и этот README.

## Схема

```
Home Assistant Voice Preview Edition   (микрофон и динамик)
                │ Wi-Fi
                ▼
BTC-T37: Home Assistant OS             (умный дом, магазин приложений)
                │ домашняя сеть
                ▼
Сервер: Ryzen 9 5950X + 2 × RTX 3070 8 ГБ, Ubuntu 26.04 + Docker
   ├─ Whisper  — речь в текст        порт 10300  (GPU)
   ├─ Piper    — озвучка ответов     порт 10200  (CPU)
   └─ Ollama   — свободный разговор  порт 11434  (GPU, по желанию)
```

## Состояние проекта

| Часть | Состояние |
|---|---|
| Выбор схемы | Сделано |
| Скрипт `sDeMoNs_HA_install_in_Ubuntu26.sh` | Написан |
| Проверка скрипта | Синтаксис, ShellCheck (только информационные замечания), пробный прогон шагов 5, 6 и 7 (вариант Docker) с имитацией команд |
| Запуск на настоящем сервере | **Ещё не проверялся** |
| Установка HAOS на диск BTC-T37 | Не подтверждена |
| Подключение Voice Preview Edition | Впереди |

## Что делает скрипт

Интерактивное меню на русском языке с подсказками:

1. Проверка системы
2. Драйвер NVIDIA (если ещё не работает)
3. Docker из официального репозитория
4. NVIDIA Container Toolkit
5. Настройки: IP-адреса, выбор видеокарт, модель Whisper, русский голос, модель Ollama
6. Запуск Whisper и Piper
7. Ollama (использует уже установленную или ставит в Docker)
8. Проверка, что службы отвечают
9. Пошаговые подсказки для Home Assistant и Voice Preview Edition

## Запуск

На **сервере** (не на BTC-T37), без `sudo`:

```bash
bash sDeMoNs_HA_install_in_Ubuntu26.sh
```

В первый раз выберите пункт `a` (пройти всё по порядку). Если скрипт установит драйвер NVIDIA, перезагрузите сервер и запустите его снова.

Файлы настроек и данные лежат в `~/sdemons-voice/`.

## Установка Home Assistant OS на BTC-T37

1. Загрузить BTC-T37 в режиме UEFI с флешки Ubuntu или Xubuntu без установки.
2. Скачать [образ HAOS 18.4 для x86-64](https://github.com/home-assistant/operating-system/releases/download/18.4/haos_generic-x86-64-18.4.img.xz).
3. В программе «Диски» выбрать внутренний диск → «Восстановить образ диска». **Всё на диске будет стёрто.**
4. Выключить, вынуть флешку, включить с подключённым сетевым кабелем.
5. Открыть `http://homeassistant.local:8123`.

## Важно знать

- Закрепите IP сервера в роутере, иначе Home Assistant потеряет связь с голосовыми службами.
- Не пробрасывайте порты 10200, 10300 и 11434 в интернет.
- После установки перезагрузите сервер и повторите пункт 8: службы привязаны к IP в локальной сети, и нужно убедиться, что они поднимаются сами.
- Большая модель в Ollama может занять видеопамять, нужную Whisper.
- Ошибки Whisper на видеокарте могут проявиться только при первом распознавании: смотрите логи (пункт `l`).
- Активационное слово Voice Preview Edition английское, например «Okay Nabu», команды после него можно говорить по-русски.

## Ссылки

- [Home Assistant: Generic x86-64](https://www.home-assistant.io/installation/generic-x86-64/)
- [Docker Engine для Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
- [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
- [linuxserver/faster-whisper](https://github.com/linuxserver/docker-faster-whisper)
- [Wyoming Piper](https://github.com/OHF-Voice/wyoming-piper)
- [Ollama в Docker](https://docs.ollama.com/docker)
