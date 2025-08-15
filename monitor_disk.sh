
# ==================================================
# 4. MONITORAMENTO DE DISCO - monitor_disk.sh
# ==================================================

#!/bin/bash

BACKUP_MOUNT="/backup"
ROOT_MOUNT="/"
WARNING_THRESHOLD=75
CRITICAL_THRESHOLD=85
EMAIL="admin@empresa.local"
LOG_FILE="/var/log/disk_monitor.log"
ALERT_FILE="/tmp/disk_alerts.log"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log_message() {
    local level="$1"
    local message="$2"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    case $level in
        "INFO")
            echo -e "${GREEN}[$timestamp]${NC} [INFO] $message" | tee -a "$LOG_FILE"
            ;;
        "WARN")
            echo -e "${YELLOW}[$timestamp]${NC} [WARN] $message" | tee -a "$LOG_FILE"
            ;;
        "CRIT")
            echo -e "${RED}[$timestamp]${NC} [CRIT] $message" | tee -a "$LOG_FILE"
            ;;
    esac
}

check_disk_usage() {
    local mount_point="$1"
    local description="$2"
    
    if [ ! -d "$mount_point" ]; then
        log_message "WARN" "Ponto de montagem não encontrado: $mount_point"
        return 1
    fi
    
    local disk_info=$(df "$mount_point" | tail -n 1)
    local usage_percent=$(echo "$disk_info" | awk '{print $5}' | sed 's/%//')
    local used_space=$(echo "$disk_info" | awk '{print $3}')
    local available_space=$(echo "$disk_info" | awk '{print $4}')
    local total_space=$(echo "$disk_info" | awk '{print $2}')
    
    local used_human=$(numfmt --to=iec --from-unit=1024 $used_space)
    local available_human=$(numfmt --to=iec --from-unit=1024 $available_space)
    local total_human=$(numfmt --to=iec --from-unit=1024 $total_space)
    
    log_message "INFO" "$description ($mount_point):"
    log_message "INFO" "  - Uso: ${usage_percent}% (${used_human}/${total_human})"
    log_message "INFO" "  - Disponível: ${available_human}"
    
    local alert_level=""
    local alert_message=""
    
    if [ "$usage_percent" -ge "$CRITICAL_THRESHOLD" ]; then
        alert_level="CRÍTICO"
        alert_message="⚠️  ALERTA CRÍTICO: $description com ${usage_percent}% de uso!"
        log_message "CRIT" "$alert_message"
        echo "$(date): CRITICAL - $mount_point at ${usage_percent}%" >> "$ALERT_FILE"
        
        if [[ "$mount_point" == *"backup"* ]]; then
            log_message "CRIT" "Sugestões de limpeza:"
            log_message "CRIT" "  - Executar limpeza de backups antigos"
            log_message "CRIT" "  - Verificar logs antigos em /var/log"
            log_message "CRIT" "  - Considerar aumentar retenção de snapshots"
        fi
        
    elif [ "$usage_percent" -ge "$WARNING_THRESHOLD" ]; then
        alert_level="AVISO"
        alert_message="⚠️  AVISO: $description com ${usage_percent}% de uso"
        log_message "WARN" "$alert_message"
        echo "$(date): WARNING - $mount_point at ${usage_percent}%" >> "$ALERT_FILE"
    else
        alert_level="OK"
        log_message "INFO" "✅ $description: Espaço OK (${usage_percent}%)"
    fi
    
    if [ "$alert_level" != "OK" ]; then
        send_alert_email "$alert_level" "$alert_message" "$mount_point" "$usage_percent" "$available_human"
    fi
    
    return 0
}

send_alert_email() {
    local level="$1"
    local message="$2"
    local mount="$3"
    local usage="$4"
    local available="$5"
    
    local subject="[$level] Alerta de Disco - $(hostname)"
    local body="ALERTA DE MONITORAMENTO DE DISCO

Servidor: $(hostname)
Data/Hora: $(date)
Ponto de Montagem: $mount
Uso Atual: ${usage}%
Espaço Disponível: $available

Detalhes:
$message

---
Sistema de Monitoramento Automático"

    if command -v mail >/dev/null 2>&1; then
        echo "$body" | mail -s "$subject" "$EMAIL" 2>/dev/null
        if [ $? -eq 0 ]; then
            log_message "INFO" "Email de alerta enviado para: $EMAIL"
        else
            log_message "WARN" "Falha ao enviar email"
        fi
    else
        log_message "WARN" "Sistema de email não configurado"
    fi
    
    echo "$(date): $level - $message" >> "/tmp/backup_alerts.log"
}

show_large_files() {
    local mount_point="$1"
    local description="$2"
    
    log_message "INFO" "Top 5 maiores diretórios em $description:"
    
    timeout 30 du -h "$mount_point"/* 2>/dev/null | sort -hr | head -5 | while read size dir; do
        log_message "INFO" "  - $size: $dir"
    done
    
    if [[ "$mount_point" == *"backup"* ]]; then
        log_message "INFO" "Análise específica do backup:"
        
        if [ -d "/backup/compressed" ]; then
            local compressed_count=$(find /backup/compressed -name "*.tar.gz" 2>/dev/null | wc -l)
            local compressed_size=$(du -sh /backup/compressed 2>/dev/null | cut -f1)
            log_message "INFO" "  - Backups comprimidos: $compressed_count arquivos ($compressed_size)"
        fi
        
        if [ -d "/backup/snapshots" ]; then
            local snapshot_count=$(find /backup/snapshots -maxdepth 1 -name "backup_*" -type d 2>/dev/null | wc -l)
            local snapshot_size=$(du -sh /backup/snapshots 2>/dev/null | cut -f1)
            log_message "INFO" "  - Snapshots: $snapshot_count versões ($snapshot_size)"
        fi
    fi
}

main() {
    log_message "INFO" "=========================================="
    log_message "INFO" "INICIANDO MONITORAMENTO DE DISCO"
    log_message "INFO" "=========================================="
    log_message "INFO" "Servidor: $(hostname)"
    log_message "INFO" "Limites: Warning=${WARNING_THRESHOLD}%, Critical=${CRITICAL_THRESHOLD}%"
    
    check_disk_usage "$ROOT_MOUNT" "Sistema Raiz"
    
    if [ -d "$BACKUP_MOUNT" ]; then
        check_disk_usage "$BACKUP_MOUNT" "Disco de Backup"
        show_large_files "$BACKUP_MOUNT" "Disco de Backup"
    else
        log_message "INFO" "Disco de backup não encontrado em: $BACKUP_MOUNT"
    fi
    
    for mount in /home /tmp /var; do
        if mountpoint -q "$mount" 2>/dev/null; then
            check_disk_usage "$mount" "Montagem $(basename $mount)"
        fi
    done
    
    if [ -f "$ALERT_FILE" ]; then
        local recent_alerts=$(tail -10 "$ALERT_FILE" 2>/dev/null | wc -l)
        if [ "$recent_alerts" -gt 0 ]; then
            log_message "INFO" "Alertas recentes: $recent_alerts (veja $ALERT_FILE)"
        fi
    fi
    
    log_message "INFO" "=========================================="
    log_message "INFO" "MONITORAMENTO CONCLUÍDO"
    log_message "INFO" "=========================================="
}

case "${1:-monitor}" in
    --help|-h)
        echo "Uso: $0 [opções]"
        echo "Opções:"
        echo "  --help, -h     Mostrar esta ajuda"
        echo "  --test         Executar teste com limites baixos"
        echo "  --clean        Limpar logs antigos"
        echo "  monitor        Executar monitoramento normal (padrão)"
        exit 0
        ;;
    --test)
        echo "Modo de teste (limites baixos para demonstração)"
        WARNING_THRESHOLD=1
        CRITICAL_THRESHOLD=2
        ;;
    --clean)
        echo "Limpando logs antigos..."
        find "$(dirname "$LOG_FILE")" -name "disk_monitor*.log" -mtime +30 -delete 2>/dev/null
        find /tmp -name "*alert*.log" -mtime +7 -delete 2>/dev/null
        echo "Limpeza concluída"
        exit 0
        ;;
esac

main