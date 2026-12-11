#!/usr/bin/env bash
# sDeMoNs_HA_shortcuts_patch.sh
# Делает на рабочем столе два ярлыка: START-Whisper и STOP-Whisper.
# Они запускают и останавливают все службы голоса: Whisper, Piper и Ollama (контейнеры sdemons-*).
# Ваши остальные программы (Telegram-бот, Stable Diffusion) не трогаются.
# Запуск на сервере:  bash sDeMoNs_HA_shortcuts_patch.sh          (без sudo)
# Удаление:           bash sDeMoNs_HA_shortcuts_patch.sh remove

set -euo pipefail

APP="$HOME/sdemons-voice"
VOICE="$APP/compose.yaml"
OLL="$APP/compose.ollama.yaml"
HELPER="${HELPER:-/usr/local/sbin/sdemons-voice-ctl}"
SUDOERS="${SUDOERS:-/etc/sudoers.d/sdemons-voice}"
USER_NAME=$(id -un)

die() { echo "[ОШИБКА] $*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "Запустите без sudo."

DESKTOP=$(xdg-user-dir DESKTOP 2>/dev/null || true)
[[ -n "$DESKTOP" && "$DESKTOP" != "$HOME" ]] || DESKTOP="$HOME/Desktop"
APPS="$HOME/.local/share/applications"

if [[ "${1:-}" == "remove" ]]; then
    rm -f "$DESKTOP/START-Whisper.desktop" "$DESKTOP/STOP-Whisper.desktop" \
          "$APPS/START-Whisper.desktop" "$APPS/STOP-Whisper.desktop" \
          "$APP/START-Whisper.sh" "$APP/STOP-Whisper.sh"
    sudo rm -f "$HELPER" "$SUDOERS"
    echo "[OK] Ярлыки и помощник удалены. Службы не затронуты."
    exit 0
fi

[[ -f "$VOICE" ]] || die "Нет $VOICE. Сначала нужен основной установщик."
command -v docker >/dev/null || die "Docker не найден."

echo "Будет сделано:"
echo "  - помощник $HELPER (запускает и останавливает только контейнеры sdemons-*)"
echo "  - правило sudo: пользователю $USER_NAME разрешены только команды start и stop этого помощника"
echo "  - ярлыки на рабочем столе: $DESKTOP"
read -r -p "Продолжить? [y/N]: " a
[[ "$a" =~ ^([yY]|[дД])$ ]] || exit 0

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# ---- помощник, выполняется от root ----
cat > "$TMP/helper" <<EOF
#!/usr/bin/env bash
# Создан sDeMoNs_HA_shortcuts_patch.sh
set -u
VOICE="$VOICE"
OLL="$OLL"
dc() { docker compose -f "\$1" "\${@:2}"; }
case "\${1:-}" in
    start)
        dc "\$VOICE" up -d
        [[ -f "\$OLL" ]] && dc "\$OLL" up -d
        ;;
    stop)
        [[ -f "\$OLL" ]] && dc "\$OLL" stop
        dc "\$VOICE" stop
        ;;
    status)
        docker ps --filter name=sdemons- --format 'table {{.Names}}\t{{.Status}}'
        ;;
    *) echo "Использование: \$0 start|stop|status" >&2; exit 2 ;;
esac
EOF

printf '%s ALL=(root) NOPASSWD: %s start, %s stop\n' "$USER_NAME" "$HELPER" "$HELPER" > "$TMP/sudoers"
if command -v visudo >/dev/null; then
    visudo -cf "$TMP/sudoers" >/dev/null || die "Правило sudo не прошло проверку."
fi

sudo install -m 0755 -o root -g root "$TMP/helper" "$HELPER"
sudo install -m 0440 -o root -g root "$TMP/sudoers" "$SUDOERS"

# ---- скрипты кнопок ----
mkbtn() { # mkbtn ИМЯ ДЕЙСТВИЕ ТЕКСТ_УСПЕХА ТЕКСТ_ОШИБКИ
    cat > "$APP/$1.sh" <<EOF
#!/usr/bin/env bash
if sudo -n $HELPER $2; then msg="$3"; else msg="$4"; fi
command -v notify-send >/dev/null && notify-send "Whisper / голос Home Assistant" "\$msg"
echo "\$msg"
EOF
    chmod +x "$APP/$1.sh"
}
mkbtn START-Whisper start "Запущено: Whisper, Piper, Ollama" "Не удалось запустить, смотрите: sudo docker ps -a"
mkbtn STOP-Whisper stop "Остановлено: Whisper, Piper, Ollama. После перезагрузки сами не запустятся, нажмите START-Whisper" "Не удалось остановить"

# ---- ярлыки ----
mkdir -p "$DESKTOP" "$APPS"
mkdesktop() { # mkdesktop ИМЯ ИКОНКА
    for d in "$DESKTOP" "$APPS"; do
        cat > "$d/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$1
Comment=Голосовые службы Home Assistant на этом сервере
Exec=$APP/$1.sh
Icon=$2
Terminal=false
Categories=Utility;
EOF
        chmod +x "$d/$1.desktop"
        gio set "$d/$1.desktop" metadata::trusted true 2>/dev/null || true
    done
}
mkdesktop START-Whisper media-playback-start
mkdesktop STOP-Whisper media-playback-stop

echo
echo "[OK] Готово. Если ярлык показывает значок с замком или шестерёнкой:"
echo "     правый клик по нему -> «Разрешить запуск»."
echo
echo "Проверка автозапуска после перезагрузки:"
printf '  Docker включён при загрузке: '; systemctl is-enabled docker 2>/dev/null || echo "неизвестно"
for c in sdemons-whisper sdemons-piper sdemons-ollama; do
    p=$(sudo docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "$c" 2>/dev/null || echo "нет контейнера")
    printf '  %-16s политика перезапуска: %s\n' "$c" "$p"
done
echo "  (должно быть: unless-stopped)"
