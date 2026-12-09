#!/usr/bin/env bash
export PATH="/usr/local/sbin:/usr/local/bin:/sur/sbin:/usr/bin:/sbin:/bin"
APP_NAME="agent-app-linux-arm64"

TARGET_PORT=15034

echo "===== Health Check ====="

PID=$(pgrep -f -n "$APP_NAME")

if [ -z "$PID" ] ; then
	echo "Checking process '$APP_NAME'...[FAIL]"
	exit 1
fi
echo "Checking process '$APP_NAME'... [OK] (PID: $PID)"

if ! ss -tln | grep -q ":${TARGET_PORT} "; then
	echo "Checking port ${TARGET_PORT}...[FAIL]"
	exit 1
fi
echo "Checking port ${TARGET_PORT}... [OK]"

if ! sudo ufw status 2>/dev/null | grep -q "Status: active"; then
	echo "[WARNING] Firewall (UFW) is NOT active!"

else
	echo "Checking firewall (UFW)... [OK]"
fi


CPU_USAGE=$(LC_ALL=C top -bn2 -d 0.2 | grep "Cpu(s)" | tail -n 1 | awk '{gsub(/,/, " "); for(i=1;i<=NF;i++) if($i=="id") {printf "%.1f\n", 100 - $(i-1); exit}}')
MEM_USAGE=$(free | awk '/^Mem:/ {printf "%.1f", ($3/$2)*100}')
DISK_USAGE=$(df -P / | awk 'NR==2 {gsub(/%/,"",$5); print $5}')

if awk -v val="$CPU_USAGE" -v limit=20 'BEGIN { exit !(val > limit) }' ; then
	echo "[WARNING] Threshold exceeded (CPU ${CPU_USAGE}% > 20%)"
	
fi

if awk -v val="$MEM_USAGE" -v limit=10 'BEGIN { exit !(val > limit) }' ; then
        echo "[WARNING] Threshold exceeded (MEM ${MEM_USAGE}% > 10%)"

fi

if awk -v val="$DISK_USAGE" -v limit=80 'BEGIN { exit !(val > limit) }' ; then
        echo "[WARNING] Threshold exceeded (DISK ${DISK_USAGE}% > 80%)"

fi

echo "CPU Usage: ${CPU_USAGE}%"
echo "MEM Usage: ${MEM_USAGE}%"
echo "DISK Usage: ${DISK_USAGE}%"

LOG_FILE="/var/log/agent-app/monitor.log"
MAX_SIZE=$((10 * 1024 * 1024))
MAX_FILES=10

if [ -f "$LOG_FILE" ]; then
	FILE_SIZE=$(stat -c%s "$LOG_FILE")
	if [ "$FILE_SIZE" -ge "$MAX_SIZE" ]; then
		for ((i=MAX_FILES-1; i>=1; i--)); do
			if [ -f "${LOG_FILE}.${i}" ]; then
				mv "${LOG_FILE}.${i}" "${LOG_FILE}.$((i+1))"
			fi
		done
		mv "$LOG_FILE" "${LOG_FILE}.1"
	fi
fi

TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")
echo "[${TIMESTAMP}] PID:${PID} CPU:${CPU_USAGE}% MEM:${MEM_USAGE}% DISK_USED:${DISK_USAGE}%" >> "$LOG_FILE"
echo "[INFO] Log appended: $LOG_FILE"
