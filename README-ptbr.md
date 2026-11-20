# cPanel Change Account IP (`cp-chgacctip`)

Readme: [EN](README.md)

![License](https://img.shields.io/github/license/sr00t3d/cpanel-chgacctip) ![Shell Script](https://img.shields.io/badge/language-Bash-green.svg)

<img width="700" alt="cPanel Change Account IP" src="cp-chgacctip-cover.webp" />

Utilitário Bash moderno e defensivo para migrar o endereço IPv4 (dedicado ou compartilhado) de uma conta cPanel/WHM de forma coordenada entre zonas BIND9/Named, `httpd.conf` do EasyApache 4/3, `/var/cpanel/users/<user>` e `/var/cpanel/userdata/<user>/*` (incluindo `_SSL`), com backup automático com timestamp, rollback em 1 comando, incremento seguro de serial SOA, modo `--dry-run` e integração opcional com `whmapi1 setsiteip`.

## Funcionalidades (v2.0.0)

* **Suporte a EasyApache 4 e 3:** Detecta automaticamente `/etc/apache2/conf/httpd.conf` (EA4) e `/usr/local/apache/conf/httpd.conf` (EA3), identificando VirtualHosts por `SuexecUserGroup`, `AssignUserID`, `suPHP_UserGroup` e `DocumentRoot /home*/<user>/`.
* **Incremento Seguro de Serial SOA + `named-checkzone`:** Garante serial monotônico (`max(YYYYMMDD01, atual + 1)`), ignora `127.0.0.1` e valida zonas modificadas com `named-checkzone`.
* **Backup Automático e Rollback em 1 Comando:** Salva todos os arquivos antes da edição em `/var/backups/cp-chgacctip/<user>_<timestamp>/` e restaura tudo com `--rollback <dir>`.
* **Simulação, Inspeção e JSON:** Pré-visualize alterações sem tocar em arquivos (`--dry-run`), audite o estado atual da conta (`--status <user>`) e exporte resumo estruturado em JSON (`-o json`).
* **Modo Oficial WHM API Opcional:** Use `--mode whmapi` para delegar ao `whmapi1 setsiteip` oficial ou mantenha `--mode direct` (padrão) para migrações diretas com backup/rollback mesmo se o daemon WHM estiver indisponível.
* **Lock Seguro e Retrocompatibilidade:** Libera `httpd.conf.lock` via `trap` ao sair e mantém compatibilidade com a sintaxe posicional legada `./cp-chgacctip.sh <user> <new_ip> [y|n]`.

## Pré-requisitos

* `bash` 4.0+
* Servidor Linux com cPanel/WHM (privilégios de `root`)
* Utilitários padrão (`awk`, `grep`, `sort`) e, opcionalmente, `named-checkzone`, `rndc`, `whmapi1`

## Exemplos Práticos

**Inspecionar IP atual, zonas DNS e userdata de uma conta:**
```bash
sudo ./cp-chgacctip.sh --status labacct
```

**Simular a troca de IP sem alterar nenhum arquivo:**
```bash
sudo ./cp-chgacctip.sh --dry-run labacct 198.51.100.42
```

**Aplicar troca de IP com backup automático e rebuild dos serviços:**
```bash
sudo ./cp-chgacctip.sh labacct 198.51.100.42 --rebuild
```

**Reverter tudo a partir do backup gerado:**
```bash
sudo ./cp-chgacctip.sh --rollback /var/backups/cp-chgacctip/labacct_20261119_235138 --rebuild
```

## Exemplo de Saída Real

```text
[->] cPanel Change Account IP v2.0.0 - labacct: 192.0.2.1 -> 198.51.100.42
[+] Updated DNS zone: /var/named/labtest.example.com.db (SOA: 2026111901 -> 2026111902)
[+] Updated /var/cpanel/users/labacct (IP=198.51.100.42)
[+] Updated userdata: /var/cpanel/userdata/labacct/labtest.example.com
[+] Updated userdata: /var/cpanel/userdata/labacct/labtest.example.com_SSL
================================================================================
 CP-CHGACCTIP v2.0.0 SUMMARY
================================================================================
 Account           : labacct
 IP Transition     : 192.0.2.1 -> 198.51.100.42
 Domains Detected  : 2 (labtest.example.com shop.labtest.example.com)
 DNS Zones Updated : 1
 Apache VHosts     : 0
 User/Userdata     : 3
 Services Rebuilt  : false
 Backup / Rollback : /var/backups/cp-chgacctip/labacct_20261119_235138
================================================================================
```

## Tutorial Detalhado

Confira o guia completo no blog: [**Trocar IP de Conta no cPanel**](https://perciocastelo.com.br/blog/change-ip-account-on-cpanel.html)

## Licença

Este projeto é distribuído sob a licença [Apache License 2.0](LICENSE).

---
Autor: **Percio Castelo**  
Contato: [contato@perciocastelo.com.br](mailto:contato@perciocastelo.com.br)  
Website: [https://perciocastelo.com.br](https://perciocastelo.com.br)
