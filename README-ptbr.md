# cPanel Alterar IP da Conta

Leia-me: [EN](README.md)

![License](https://img.shields.io/github/license/sr00t3d/cpanel-chgacctip) ![Shell Script](https://img.shields.io/badge/language-Bash-green.svg)

<img width="700" src="cp-chgacctip-cover.webp" />

> **Reescrita em Bash do utilitário Perl original chgacctip da HostGator**

Um script em Bash para alterar o endereço IP dedicado de uma conta cPanel, atualizando zonas DNS, configuração do Apache e arquivos de dados do usuário do cPanel.

## Sobre

Este projeto é uma **reescrita em Bash** do script Perl original `chgacctip` criado pela **HostGator.com, LLC** em 2012. O script automatiza o processo complexo de alterar o endereço IP dedicado de uma conta cPanel em múltiplos arquivos do sistema.

### Por que uma Reescrita em Bash?

- **Sem dependências de Perl** - Usa ferramentas Unix padrão
- **Depuração mais fácil** - Fluxo de código mais simples
- **Melhor tratamento de erros** - Continua a operação mesmo que um componente não tenha nada para alterar
- **Mesma funcionalidade** - 100% compatível com o comportamento original

## Referência Original

```perl
#!/usr/bin/perl
# chgacctip
# altera uma conta para o IP especificado
# https://gatorwiki.hostgator.com/Admin/ChgAcctIP 
# http://git.toolbox.hostgator.com/chgacctip 
# Envie todos os relatórios de bugs em bugs.hostgator.com
#
# (C) 2012 - HostGator.com, LLC
```

**Autor Original**: HostGator.com, LLC  
**Data Original**: 2012  
**Propósito Original**: Alterar o IP dedicado de contas cPanel

## Recursos

| Recurso | Descrição | Original | Esta Versão |
|----------|------------|----------|-------------|
| Alterar zonas DNS | Atualiza arquivos de zona BIND | ✅ | ✅ |
| Alterar IP do Apache | Atualiza VirtualHosts no httpd.conf | ✅ | ✅ |
| Atualizar arquivo de usuário cPanel | Altera IP em /var/cpanel/users/ | ✅ | ✅ |
| Atualizar arquivos userdata | Altera IP em /var/cpanel/userdata/ | ✅ | ✅ |
| Lidar com domínios SSL | Atualiza arquivos userdata _SSL | ✅ | ✅ |
| Atualizar serial DNS | Incrementa serial SOA | ✅ | ✅ |
| Bloqueio de arquivo | Evita edições simultâneas no Apache | ✅ | ✅ |
| Reconstruir serviços | rndc reload opcional + reinício do Apache | ✅ | ✅ |
| Continuar em caso de "falha" | Não para se o DNS já estiver correto | ❌ | ✅ |

## Requisitos

- **Bash** 4.0+
- Servidor **cPanel/WHM**
- Acesso root (modifica arquivos do sistema)
- Ferramentas Unix padrão: `grep`, `sed`, `date`, `cat`

## Instalação

```bash
# Clonar ou baixar
curl -O https://raw.githubusercontent.com/sr00t3d/cpanel-chgacctip/refs/heads/main/chgacctip.sh

# Tornar executável
chmod +x chgacctip.sh

# Opcional: mover para o PATH
sudo mv chgacctip.sh /usr/local/bin/chgacctip
```

## Uso

```bash
chgacctip.sh username NEW_IP [y|n]
```

### Argumentos

| Argumento | Descrição | Obrigatório | Padrão |
|------------|------------|------------|--------|
| `username` | Nome de usuário da conta cPanel | Sim | - |
| `NEW_IP` | Novo endereço IP dedicado | Sim | - |
| `y` ou `n` | Reconstruir/reiniciar serviços | Não | `n` |

## Exemplos

### 1. Alterar IP (Sem Reconstrução)

Alterar IP em todos os arquivos de configuração sem reiniciar os serviços:

```bash
./chgacctip.sh dominio123 192.168.1.100
```

**Saída:**
```bash
Alterando conta dominio123 de 51.79.52.232 para 192.168.1.100
Alterando IP no named.
DNS: 2 domínio(s) modificados: dominio123.com.br dominio123.net
Alterando IP na configuração do apache.
HTTPD: 2 domínio(s) modificados: dominio123.com.br dominio123.net
Alterando IP nos arquivos de usuário do cPanel.
IP atualizado no arquivo de usuário
Userdata modificado para o domínio dominio123.com.br
Userdata modificado para o domínio dominio123.net
Userdata SSL modificado para o domínio dominio123.com.br
Concluído!
```

### 2. Alterar IP (Com Reconstrução)

Alterar IP e reiniciar todos os serviços:

```bash
./chgacctip.sh dominio123 192.168.1.100 y
```

**Saída:**
```bash
Alterando conta dominio123 de 51.79.52.232 para 192.168.1.100
Alterando IP no named.
DNS: 2 domínio(s) modificados: dominio123.com.br dominio123.net
Alterando IP na configuração do apache.
HTTPD: 2 domínio(s) modificados: dominio123.com.br dominio123.net
Alterando IP nos arquivos de usuário do cPanel.
IP atualizado no arquivo de usuário
Userdata modificado para o domínio dominio123.com.br
Userdata SSL modificado para o domínio dominio123.com.br
Iniciando processo de reconstrução...
Recarregando configuração do named.
Atualizando cache de dados do usuário.
Atualizando userdomains.
Reconstruindo httpd.conf
Reiniciando apache.
Concluído!
```

### 3. IP Já Correto (Caso Limite)

Se o IP já estiver correto, o DNS é ignorado, mas o Apache ainda é verificado:

```bash
./chgacctip.sh dominio123 51.79.52.232
```

**Saída:**
```bash
Alterando conta dominio123 de 51.79.52.232 para 51.79.52.232
Nota: IP antigo e novo são iguais. O DNS será ignorado, mas Apache/userdata serão verificados.
Alterando IP no named.
Nenhum domínio contém 51.79.52.232.
Alterando IP na configuração do apache.
HTTPD: 2 domínio(s) modificados: dominio123.com.br dominio123.net
Alterando IP nos arquivos de usuário do cPanel.
IP atualizado no arquivo de usuário
Userdata modificado para o domínio dominio123.com.br
Concluído!
```

## O Que Ele Altera

### 1. Arquivos de Zona DNS (`/var/named/`)

Atualiza registros A e incrementa o serial SOA:

```bash
# Antes
example.com.    14400   IN  A   192.168.1.100
2024010101      ; Serial

# Depois
example.com.    14400   IN  A   192.168.1.200
2024030312      ; Serial (timestamp atualizado)
```

Também verifica `/var/named/chroot/var/named/` se existir.

### 2. Configuração do Apache (`/usr/local/apache/conf/httpd.conf`)

Atualiza diretivas VirtualHost:

```apache
# Antes
<VirtualHost 192.168.1.100:80>
    ServerName example.com
    suPHP_UserGroup dominio123 dominio123
    ...
</VirtualHost>

# Depois
<VirtualHost 192.168.1.200:80>
    ServerName example.com
    suPHP_UserGroup dominio123 dominio123
    ...
</VirtualHost>
```

### 3. Arquivo de Usuário do cPanel (`/var/cpanel/users/username`)

Atualiza o IP principal:

```bash
# Antes
IP=192.168.1.100

# Depois
IP=192.168.1.200
```

### 4. Arquivos Userdata (`/var/cpanel/userdata/username/`)

Atualiza configuração por domínio:

```yaml
# /var/cpanel/userdata/username/example.com
# Antes
ip: 192.168.1.100

# Depois
ip: 192.168.1.200
```

Também atualiza versões SSL (`example.com_SSL`).

## Comparação com o Original

| Aspecto | Original em Perl | Versão em Bash |
|-----------|------------------|----------------|
| Operações de arquivo | `open`, `print`, `close` | `while read`, `echo`, redirecionamento |
| Substituição de string | `s/old/new/g` | `${var//old/new}` |
| Arrays | `@array` | `array=()` |
| Correspondência Regex | `=~ /regex/` | `[[ =~ ]]` |
| Atualização de serial DNS | Regex Perl | Substituição de padrão Bash |
| Bloqueio de arquivo | Rastreamento manual de PID | Similar com `$$` |
| Tratamento de erros | Para em qualquer erro | Continua se o componente não tiver alterações |
| Análise do Apache | Máquina de estados | Máquina de estados com flags |

## Recursos de Segurança

### Bloqueio de Arquivo

Evita edições simultâneas no `httpd.conf`:

```bash
Arquivo de bloqueio encontrado, aguardando...
  aguardando desbloqueio do arquivo (1/10)...
  aguardando desbloqueio do arquivo (2/10)...
```

### Validação de IP

Valida tanto o IP antigo quanto o novo:

```bash
Erro: Não é um endereço IP válido. Saindo.
Erro: Octeto de IP inválido: 256
```

### Comportamento de Backup

O script modifica arquivos **diretamente**. Recomenda-se fazer backup antes de executar:

```bash
# Backup das zonas DNS
cp -a /var/named/*.db /backup/named/

# Backup da configuração do Apache
cp /usr/local/apache/conf/httpd.conf /backup/httpd.conf.bak

# Backup dos arquivos cPanel
cp -a /var/cpanel/users/username /backup/
cp -a /var/cpanel/userdata/username /backup/
```

## Solução de Problemas

### "Usuário não existe"
```bash
Erro: Usuário dominio123 não existe
```
Verifique se o nome de usuário existe em `/var/cpanel/users/`.

### "Não é possível determinar o IP antigo"
O arquivo do usuário pode estar corrompido ou sem a linha `IP=`.

### "Nenhum domínio contém X.X.X.X"
Isso **não é um erro** - significa que as zonas DNS já possuem o IP correto ou não contêm o IP antigo.

### Arquivo de bloqueio do Apache preso
Se o arquivo de bloqueio persistir:
```bash
rm -f /usr/local/apache/conf/httpd.conf.lock
```

### Serviços falham ao reiniciar
Verifique os serviços individualmente:
```bash
rndc reload                    # DNS
/scripts/rebuildhttpdconf      # Configuração do Apache
/etc/init.d/httpd graceful     # Apache
```

## Notas Importantes

1. **Sempre teste primeiro** em uma conta não produtiva
2. **Faça backup de todos os arquivos** antes de executar
3. **Execute como root** (necessário para modificar arquivos)
4. **Propagação DNS** leva tempo (dependente do TTL)
5. **Reinício gracioso do Apache** mantém conexões ativas durante a troca

## Créditos

- **Autor Original**: HostGator.com, LLC
- **Data Original**: 2012
- **Reescrita em Bash**: 2026
- **Propósito**: Ferramenta de administração de sistemas para servidores cPanel/WHM

## Links

- Wiki original da HostGator: `https://gatorwiki.hostgator.com/Admin/ChgAcctIP`
- Repositório original: `http://git.toolbox.hostgator.com/chgacctip`

## Aviso Legal

> [!WARNING]
> Este software é fornecido "como está". Sempre garanta que você tenha permissão explícita antes de executá-lo. O autor não é responsável por qualquer uso indevido, consequências legais ou impacto em dados causados por esta ferramenta.

## Tutorial Detalhado

Para um guia completo passo a passo, confira meu artigo completo:

👉 [**Alterar IP de Conta no cPanel**](https://perciocastelo.com.br/blog/change-ip-account-on-cpanel.html)

## Licença

Este projeto está licenciado sob a **GNU General Public License v3.0**. Veja o arquivo [LICENSE](LICENSE) para mais detalhes.

---

**Nota**: Esta é uma reescrita não oficial e não suportada/patrocinada pela HostGator.