
# ==================================================
# 5. SETUP COMPLETO - setup_complete_system.sh
# ==================================================

#!/bin/bash

echo "=== CONFIGURAÇÃO COMPLETA DO SISTEMA DE BACKUP ==="

echo "1. Criando estrutura de diretórios..."
sudo mkdir -p /srv/dados/{documentos,planilhas,imagens,videos,sistemas}
sudo mkdir -p /backup/{dados_backup,compressed,logs,scripts,snapshots}
sudo chown -R kali:kali /srv/dados /backup

echo "2. Criando dados de teste..."
echo "Relatório Financeiro Q4 2024" > /srv/dados/documentos/relatorio_financeiro.txt
echo "Manual de Procedimentos v3.2" > /srv/dados/documentos/manual_proc.txt
echo "Lista de Fornecedores Atualizada" > /srv/dados/documentos/fornecedores.txt

echo "Planilha,Vendas,Trimestre" > /srv/dados/planilhas/vendas_q4.csv
echo "Produto A,15000,Q4" >> /srv/dados/planilhas/vendas_q4.csv
echo "Produto B,8500,Q4" >> /srv/dados/planilhas/vendas_q4.csv

dd if=/dev/urandom of=/srv/dados/imagens/logo_empresa.jpg bs=1M count=2 2>/dev/null
dd if=/dev/urandom of=/srv/dados/imagens/foto_evento.jpg bs=1M count=3 2>/dev/null
dd if=/dev/urandom of=/srv/dados/videos/treinamento.mp4 bs=1M count=10 2>/dev/null

echo "#!/bin/bash" > /srv/dados/sistemas/deploy.sh
echo "echo 'Deploy automatizado'" >> /srv/dados/sistemas/deploy.sh
chmod +x /srv/dados/sistemas/deploy.sh

echo "3. Configurando permissões..."
chmod +x /backup/scripts/*.sh

echo "4. Executando primeiro backup de teste..."
sudo /backup/scripts/backup_incremental.sh

echo ""
echo "=== CONFIGURAÇÃO CONCLUÍDA ==="
echo "Estrutura criada:"
tree /srv/dados /backup 2>/dev/null || find /srv/dados /backup -type f -exec ls -lh {} \;

echo ""
echo "Tamanhos:"
echo "Dados originais: $(du -sh /srv/dados | cut -f1)"
echo "Backup: $(du -sh /backup/dados_backup | cut -f1)"
if [ -f /backup/compressed/backup_latest.tar.gz ]; then
    echo "Backup comprimido: $(du -sh /backup/compressed/backup_latest.tar.gz | cut -f1)"
fi

echo ""
echo "Último log:"
sudo tail -10 /var/log/backup.log

echo ""
echo "COMANDOS PARA CRON (adicionar com 'sudo crontab -e'):"
echo "0 2 * * * /backup/scripts/backup_incremental.sh >> /var/log/backup_cron.log 2>&1"
echo "0 */4 * * * /backup/scripts/backup_snapshot.sh >> /var/log/backup_snapshot_cron.log 2>&1"
echo "0 * * * * /backup/scripts/monitor_disk.sh >> /var/log/disk_monitor_cron.log 2>&1"

echo ""
echo "Sistema de backup instalado com sucesso! ✅"