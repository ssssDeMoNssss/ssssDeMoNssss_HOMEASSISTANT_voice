#!/usr/bin/env bash
# sDeMoNs_HA_install_in_Ubuntu26.sh
# Сервер локального голоса для Home Assistant (HAOS стоит на ОТДЕЛЬНОМ компьютере).
# Ставит: Docker, NVIDIA Container Toolkit, Whisper (GPU), Piper (CPU), Ollama (по желанию).
# Запуск:  bash sDeMoNs_HA_install_in_Ubuntu26.sh      (БЕЗ sudo, пароль спросит сам)

set -uo pipefail

APP_DIR="$HOME/sdemons-voice"
CONF="$APP_DIR/settings.conf"
VOICE_YML="$APP_DIR/compose.yaml"
OLLAMA_YML="$APP_DIR/compose.ollama.yaml"

LAN_IP="" HA_IP="" WHISPER_GPU="" LLM_GPU=""
WHISPER_MODEL="deepdml/faster-whisper-large-v3-turbo-ct2"
PIPER_VOICE="ru_RU-irina-medium"
LLM_MODEL="qwen3:8b"

# ---------- оформление и вопросы ----------
title() { printf '\n\033[1;36m=== %s ===\033[0m\n' "$*"; }
hint()  { printf '\033[0;33mПодсказка:\033[0m %s\n' "$*"; }
ok()    { printf '\033[0;32m[OK]\033[0m %s\n' "$*"; }
warn()  { printf '\033[0;33m[!]\033[0m %s\n' "$*"; }
err()   { printf '\033[0;31m[ОШИБКА]\033[0m %s\n' "$*" >&2; }

ask() { # ask "Вопрос" "значение по умолчанию" -> REPLY
    read -r -p "$1 [${2}]: " REPLY || { echo; exit 1; }
    REPLY="${REPLY:-$2}"
}
confirm() { # по умолчанию НЕТ
    local a
    read -r -p "$1 [y/N]: " a || { echo; exit 1; }
    [[ "$a" =~ ^([yY]|[дД])$ ]]
}
pause() { read -r -p "Нажмите Enter, чтобы продолжить..." _ || exit 1; }
run() { printf '\033[2m$ %s\033[0m\n' "$*"; "$@" || { err "Команда не выполнилась: $*"; return 1; }; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------- настройки ----------
load_conf() {
    [[ -f "$CONF" ]] || return 0
    local k v
    while IFS='=' read -r k v; do
        case "$k" in
            LAN_IP|HA_IP|WHISPER_GPU|LLM_GPU|WHISPER_MODEL|PIPER_VOICE|LLM_MODEL) printf -v "$k" '%s' "$v" ;;
        esac
    done < "$CONF"
}
save_conf() {
    mkdir -p "$APP_DIR"
    cat > "$CONF" <<EOF
LAN_IP=$LAN_IP
HA_IP=$HA_IP
WHISPER_GPU=$WHISPER_GPU
LLM_GPU=$LLM_GPU
WHISPER_MODEL=$WHISPER_MODEL
PIPER_VOICE=$PIPER_VOICE
LLM_MODEL=$LLM_MODEL
EOF
}

# ---------- шаг 1 ----------
step_check() {
    title "Шаг 1. Проверка системы"
    local ver="неизвестно"
    [[ -r /etc/os-release ]] && ver=$(. /etc/os-release; echo "${PRETTY_NAME:-}")
    echo "Система: $ver"
    [[ "$ver" == *"26.04"* ]] || warn "Скрипт рассчитан на Ubuntu 26.04."
    [[ "$(uname -m)" == "x86_64" ]] || { err "Нужен 64-битный Intel/AMD."; return 1; }
    echo "Свободное место:"; df -h / | tail -n 1
    hint "Желательно не меньше 40 ГБ свободно: образы и модели большие."
    if have lspci; then lspci | grep -i -E 'vga|3d' || true; fi
    ok "Проверка закончена"
}

# ---------- шаг 2 ----------
step_driver() {
    title "Шаг 2. Драйвер NVIDIA"
    if have nvidia-smi && nvidia-smi -L >/dev/null 2>&1; then
        ok "Драйвер уже работает, ничего не меняю:"
        nvidia-smi --query-gpu=index,name,memory.total,driver_version --format=csv
        return 0
    fi
    warn "nvidia-smi не отвечает."
    hint "После установки драйвера нужна перезагрузка. Потом запустите скрипт снова."
    hint "При включённом Secure Boot может появиться запрос пароля MOK: запомните его."
    confirm "Установить рекомендованный драйвер через ubuntu-drivers?" || return 1
    run sudo apt-get update || return 1
    run sudo apt-get install -y ubuntu-drivers-common || return 1
    run sudo ubuntu-drivers install || return 1
    warn "Перезагрузите компьютер (sudo reboot) и запустите скрипт ещё раз."
    return 1
}

# ---------- шаг 3 ----------
step_docker() {
    title "Шаг 3. Docker"
    if have snap && snap list docker >/dev/null 2>&1; then
        err "Docker установлен через snap: с видеокартами возможны проблемы."
        hint "Сохраните данные контейнеров, удалите snap-версию вручную и повторите шаг."
        return 1
    fi
    if have docker && sudo docker compose version >/dev/null 2>&1; then
        ok "Docker и Compose уже есть: $(sudo docker --version)"
        return 0
    fi
    hint "Ставлю Docker из официального репозитория docker.com."
    confirm "Продолжить?" || return 1
    local old
    old=$(dpkg-query -W -f='${binary:Package} ${db:Status-Status}\n' \
          docker.io docker-compose docker-compose-v2 docker-doc docker-buildx podman-docker containerd runc 2>/dev/null \
          | awk '$2=="installed"{print $1}')
    if [[ -n "$old" ]]; then
        warn "Мешающие пакеты: $(echo "$old" | tr '\n' ' ')"
        warn "Их удаление остановит работающие через них контейнеры."
        confirm "Удалить эти пакеты?" || return 1
        # shellcheck disable=SC2086
        run sudo apt-get remove -y $old || return 1
    fi
    run sudo apt-get update || return 1
    run sudo apt-get install -y ca-certificates curl || return 1
    run sudo install -m 0755 -d /etc/apt/keyrings || return 1
    run sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc || return 1
    run sudo chmod a+r /etc/apt/keyrings/docker.asc || return 1
    local codename
    codename=$(. /etc/os-release; echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
    sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF || return 1
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $codename
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    run sudo apt-get update || return 1
    run sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return 1
    run sudo systemctl enable --now docker || return 1
    ok "Docker установлен"
}

# ---------- шаг 4 ----------
gpu_test() { sudo docker run --rm --gpus all ubuntu:24.04 nvidia-smi -L; }

step_toolkit() {
    title "Шаг 4. NVIDIA Container Toolkit (доступ Docker к видеокартам)"
    have docker || { err "Сначала шаг 3."; return 1; }
    if have nvidia-ctk && gpu_test; then ok "Контейнеры уже видят видеокарты"; return 0; fi
    warn "Будет перезапущен Docker: все работающие контейнеры на время остановятся."
    confirm "Продолжить?" || return 1
    run sudo apt-get update || return 1
    run sudo apt-get install -y curl gnupg ca-certificates || return 1
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
        | sudo gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg \
        || { err "Не удалось скачать ключ NVIDIA"; return 1; }
    curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
        | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
        | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null \
        || { err "Не удалось добавить репозиторий NVIDIA"; return 1; }
    run sudo apt-get update || return 1
    run sudo apt-get install -y nvidia-container-toolkit || return 1
    if [[ -f /etc/docker/daemon.json ]]; then
        run sudo cp /etc/docker/daemon.json "/etc/docker/daemon.json.bak.$(date +%s)" || return 1
    fi
    run sudo nvidia-ctk runtime configure --runtime=docker || return 1
    run sudo systemctl restart docker || return 1
    gpu_test || { err "Контейнер не видит видеокарту."; return 1; }
    ok "Видеокарты доступны в Docker"
}

# ---------- шаг 5 ----------
step_settings() {
    title "Шаг 5. Настройки"
    have nvidia-smi || { err "Сначала шаг 2 (драйвер)."; return 1; }
    local ip_guess
    ip_guess=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -n 1)
    hint "Это IP ЭТОГО сервера в домашней сети. Закрепите его в роутере (DHCP reservation),"
    hint "иначе после смены адреса Home Assistant потеряет голос."
    ask "IP этого сервера" "${LAN_IP:-$ip_guess}"; LAN_IP="$REPLY"
    [[ "$LAN_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || { err "Это не похоже на IP-адрес."; LAN_IP=""; return 1; }
    ask "IP компьютера с Home Assistant (если ещё не знаете, поставьте -)" "${HA_IP:--}"; HA_IP="$REPLY"

    local uuids=() i
    mapfile -t uuids < <(nvidia-smi --query-gpu=uuid --format=csv,noheader)
    (( ${#uuids[@]} > 0 )) || { err "Видеокарты не найдены."; return 1; }
    nvidia-smi --query-gpu=index,name,memory.total,memory.used --format=csv
    hint "Лучше разделить: одна карта для Whisper, другая для Ollama."
    ask "Номер карты для Whisper" "0"; i="$REPLY"
    [[ "$i" =~ ^[0-9]+$ && -n "${uuids[$i]:-}" ]] || { err "Нет такой карты."; return 1; }
    WHISPER_GPU="${uuids[$i]}"
    ask "Номер карты для Ollama" "$(( ${#uuids[@]} > 1 ? 1 : 0 ))"; i="$REPLY"
    [[ "$i" =~ ^[0-9]+$ && -n "${uuids[$i]:-}" ]] || { err "Нет такой карты."; return 1; }
    LLM_GPU="${uuids[$i]}"

    echo
    echo "Модель распознавания речи:"
    echo "  1) large-v3-turbo  - быстро и точно (советую)"
    echo "  2) large-v3        - тяжелее, медленнее"
    echo "  3) medium"
    echo "  4) small           - самая лёгкая из списка"
    ask "Выбор" "1"
    case "$REPLY" in
        2) WHISPER_MODEL="Systran/faster-whisper-large-v3" ;;
        3) WHISPER_MODEL="Systran/faster-whisper-medium" ;;
        4) WHISPER_MODEL="Systran/faster-whisper-small" ;;
        *) WHISPER_MODEL="deepdml/faster-whisper-large-v3-turbo-ct2" ;;
    esac
    echo
    echo "Русский голос: 1) irina (жен.)  2) dmitri (муж.)  3) denis (муж.)  4) ruslan (муж.)"
    ask "Выбор" "1"
    case "$REPLY" in
        2) PIPER_VOICE="ru_RU-dmitri-medium" ;;
        3) PIPER_VOICE="ru_RU-denis-medium" ;;
        4) PIPER_VOICE="ru_RU-ruslan-medium" ;;
        *) PIPER_VOICE="ru_RU-irina-medium" ;;
    esac
    hint "Модели Ollama нужна поддержка tools. qwen3:8b помещается в 8 ГБ, qwen3:4b легче."
    ask "Модель Ollama для Home Assistant" "$LLM_MODEL"; LLM_MODEL="$REPLY"
    save_conf
    ok "Настройки сохранены в $CONF"
}

need_conf() {
    [[ -n "$LAN_IP" && -n "$WHISPER_GPU" ]] || { err "Сначала шаг 5 (настройки)."; return 1; }
}

# порт свободен или занят нашим же контейнером
port_ok() { # port_ok ПОРТ КОНТЕЙНЕР
    sudo ss -ltnH "sport = :$1" | grep -q . || return 0
    sudo docker ps --format '{{.Names}}' | grep -qx "$2" && return 0
    err "Порт $1 уже занят другой программой. Посмотрите: sudo ss -ltnp 'sport = :$1'"
    return 1
}

# ---------- шаг 6 ----------
write_voice_yml() {
    mkdir -p "$APP_DIR/whisper" "$APP_DIR/piper"
    local tz
    tz=$(timedatectl show -p Timezone --value 2>/dev/null || echo "Etc/UTC")
    cat > "$VOICE_YML" <<EOF
name: sdemons-voice
services:
  whisper:
    image: lscr.io/linuxserver/faster-whisper:gpu
    container_name: sdemons-whisper
    environment:
      PUID: "$(id -u)"
      PGID: "$(id -g)"
      TZ: "${tz:-Etc/UTC}"
      WHISPER_MODEL: "$WHISPER_MODEL"
      WHISPER_LANG: "ru"
      WHISPER_BEAM: "5"
    volumes:
      - ./whisper:/config
    ports:
      - "$LAN_IP:10300:10300"
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              device_ids: ["$WHISPER_GPU"]
              capabilities: [gpu]
    restart: unless-stopped

  piper:
    image: rhasspy/wyoming-piper
    container_name: sdemons-piper
    command: ["--voice", "$PIPER_VOICE"]
    volumes:
      - ./piper:/data
    ports:
      - "$LAN_IP:10200:10200"
    restart: unless-stopped
EOF
}

step_voice() {
    title "Шаг 6. Whisper (речь в текст) и Piper (озвучка)"
    need_conf || return 1
    port_ok 10300 sdemons-whisper || return 1
    port_ok 10200 sdemons-piper || return 1
    write_voice_yml
    hint "Первая загрузка скачивает несколько гигабайт. Подождите."
    run sudo docker compose -f "$VOICE_YML" pull || return 1
    run sudo docker compose -f "$VOICE_YML" up -d || return 1
    ok "Контейнеры запущены. Модели могут докачиваться ещё несколько минут."
    hint "Ход загрузки виден в пункте меню l (логи)."
}

# ---------- шаг 7 ----------
ollama_native() { systemctl cat ollama.service >/dev/null 2>&1; }

ollama_wait() { # ollama_wait URL
    local _
    for _ in $(seq 1 30); do
        curl -fsS --max-time 2 "$1/api/tags" >/dev/null 2>&1 && return 0
        sleep 2
    done
    err "Ollama не отвечает по адресу $1"
    return 1
}

step_ollama() {
    title "Шаг 7. Ollama (свободный разговор, по желанию)"
    need_conf || return 1
    hint "Для команд вроде 'включи свет' Ollama не нужна."
    confirm "Настраивать Ollama?" || return 0
    have curl || run sudo apt-get install -y curl || return 1

    if ollama_native; then
        ok "Найдена ваша установленная Ollama. Модели и настройки сохраняются."
        warn "Чтобы Home Assistant мог подключиться, Ollama будет слушать все сетевые интерфейсы."
        warn "Пароля у неё нет: НЕ пробрасывайте порт 11434 в интернет на роутере."
        warn "Ollama перезапустится, текущие запросы прервутся."
        confirm "Продолжить?" || return 1
        local pin=""
        hint "Если ваша большая модель занимает обе карты, Whisper может не хватить памяти."
        hint "Ограничение одной картой замедлит большие модели. По умолчанию НЕТ."
        if [[ "$LLM_GPU" != "$WHISPER_GPU" ]] && confirm "Закрепить Ollama за отдельной картой?"; then
            pin="Environment=\"CUDA_VISIBLE_DEVICES=$LLM_GPU\""
        fi
        run sudo mkdir -p /etc/systemd/system/ollama.service.d || return 1
        printf '[Service]\nEnvironment="OLLAMA_HOST=0.0.0.0:11434"\n%s\n' "$pin" \
            | sudo tee /etc/systemd/system/ollama.service.d/zz-sdemons-ha.conf >/dev/null || return 1
        run sudo systemctl daemon-reload || return 1
        run sudo systemctl restart ollama || return 1
        ollama_wait "http://127.0.0.1:11434" || return 1
        run env OLLAMA_HOST=127.0.0.1:11434 ollama pull "$LLM_MODEL" || return 1
        if sudo ufw status 2>/dev/null | grep -q "Status: active" && [[ "$HA_IP" != "-" && -n "$HA_IP" ]]; then
            confirm "UFW включён. Разрешить порт 11434 только для $HA_IP?" \
                && run sudo ufw allow from "$HA_IP" to any port 11434 proto tcp
        fi
    else
        port_ok 11434 sdemons-ollama || return 1
        mkdir -p "$APP_DIR"
        cat > "$OLLAMA_YML" <<EOF
name: sdemons-ollama
services:
  ollama:
    image: ollama/ollama
    container_name: sdemons-ollama
    volumes:
      - ollama:/root/.ollama
    ports:
      - "$LAN_IP:11434:11434"
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              device_ids: ["$LLM_GPU"]
              capabilities: [gpu]
    restart: unless-stopped
volumes:
  ollama:
EOF
        run sudo docker compose -f "$OLLAMA_YML" up -d || return 1
        ollama_wait "http://$LAN_IP:11434" || return 1
        run sudo docker exec sdemons-ollama ollama pull "$LLM_MODEL" || return 1
    fi
    ok "Ollama готова, модель $LLM_MODEL скачана"
}

# ---------- шаг 8 ----------
wyoming_check() { # отправляет Wyoming-запрос describe и ждёт ответ
    timeout 5 bash -c 'exec 3<>"/dev/tcp/$1/$2" && printf "{\"type\":\"describe\"}\n" >&3 && head -n 1 <&3' _ "$1" "$2" 2>/dev/null \
        | grep -q '"info"'
}

step_verify() {
    title "Шаг 8. Проверка"
    need_conf || return 1
    local bad=0
    if wyoming_check "$LAN_IP" 10300; then ok "Whisper отвечает ($LAN_IP:10300)"; else warn "Whisper пока не отвечает"; bad=1; fi
    if wyoming_check "$LAN_IP" 10200; then ok "Piper отвечает ($LAN_IP:10200)"; else warn "Piper пока не отвечает"; bad=1; fi
    if curl -fsS --max-time 3 "http://$LAN_IP:11434/api/tags" >/dev/null 2>&1; then
        ok "Ollama отвечает (http://$LAN_IP:11434)"
    else
        warn "Ollama не отвечает (нормально, если вы её не настраивали)"
    fi
    nvidia-smi --query-gpu=index,name,memory.used,memory.total --format=csv
    if (( bad )); then
        hint "При первом запуске подождите 5-10 минут и повторите. Затем смотрите логи (l)."
        return 1
    fi
    hint "Окончательная проверка Whisper на видеокарте: скажите фразу из Home Assistant"
    hint "и посмотрите логи. Ошибки CUDA / libcudnn видны только при распознавании."
}

# ---------- шаг 9 ----------
step_guide() {
    title "Шаг 9. Что сделать в Home Assistant"
    local ip="${LAN_IP:-IP_СЕРВЕРА}"
    cat <<EOF
А) Whisper и Piper
   Настройки -> Устройства и службы -> Добавить интеграцию -> Wyoming Protocol
     первый раз:  хост $ip   порт 10300   (Whisper)
     второй раз:  хост $ip   порт 10200   (Piper)

Б) Ollama (если настраивали)
   Добавить интеграцию -> Ollama -> URL  http://$ip:11434 -> модель $LLM_MODEL
   В настройках разговорного агента разрешите управление Home Assistant (Assist).

В) Голосовой ассистент
   Настройки -> Голосовые ассистенты -> Добавить ассистента
     Язык:               Русский
     Диалоговый агент:   Home Assistant (или Ollama)
     Если выбрали Ollama: включите "Сначала обрабатывать команды локально"
     Распознавание речи: faster-whisper
     Синтез речи:        piper, голос $PIPER_VOICE

Г) Home Assistant Voice Preview Edition
   1. Подключите питание по USB-C.
   2. На телефоне включите Bluetooth, откройте приложение Home Assistant.
   3. Настройки -> Устройства и службы -> найденное устройство -> Настроить.
   4. Подключите его к Wi-Fi 2,4 ГГц (та же домашняя сеть).
   5. Обновите прошивку, если предложит, и выберите созданного ассистента.
   Активационное слово английское, например "Okay Nabu". Команды потом по-русски.

Д) Устройства
   Откройте доступ ассистенту только к нужным устройствам
   (Голосовые ассистенты -> Доступ) и дайте им понятные русские названия.
EOF
}

show_logs() {
    [[ -f "$VOICE_YML" ]] && sudo docker compose -f "$VOICE_YML" logs --tail 40
    [[ -f "$OLLAMA_YML" ]] && sudo docker compose -f "$OLLAMA_YML" logs --tail 20
    return 0
}

run_all() {
    local s
    for s in step_check step_driver step_docker step_toolkit step_settings step_voice step_ollama step_verify; do
        "$s" || { err "Остановился на этом шаге. Исправьте проблему и запустите снова."; return 1; }
        pause
    done
    step_guide
}

main() {
    if [[ $EUID -eq 0 ]]; then err "Запустите БЕЗ sudo: bash $0"; exit 1; fi
    load_conf
    while true; do
        title "sDeMoNs: сервер локального голоса для Home Assistant"
        cat <<'EOF'
  a) Пройти всё по порядку (советую в первый раз)
  1) Проверка системы          6) Whisper + Piper
  2) Драйвер NVIDIA            7) Ollama
  3) Docker                    8) Проверка
  4) NVIDIA Container Toolkit  9) Подсказки для Home Assistant
  5) Настройки                 l) Логи      q) Выход
EOF
        read -r -p "Ваш выбор: " choice || exit 0
        case "$choice" in
            a) run_all ;;
            1) step_check ;;
            2) step_driver ;;
            3) step_docker ;;
            4) step_toolkit ;;
            5) step_settings ;;
            6) step_voice ;;
            7) step_ollama ;;
            8) step_verify ;;
            9) step_guide ;;
            l) show_logs ;;
            q) exit 0 ;;
            *) warn "Нет такого пункта" ;;
        esac
    done
}

main "$@"
