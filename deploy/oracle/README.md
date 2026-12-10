# Servidor grátis na Oracle Cloud (São Paulo)

1. Crie a conta em https://www.oracle.com/br/cloud/free/ e escolha a **região de origem: Brasil (São Paulo/Vinhedo)**. A região não muda depois.
2. Console → Compute → Instances → Create: imagem **Ubuntu 22.04/24.04**, shape **VM.Standard.A1.Flex** (1 OCPU, 6 GB já basta; marcado "Always Free"). Se der "sem capacidade", tente outro domínio de disponibilidade ou repita mais tarde. Baixe a chave SSH.
3. Na rede da VM (VCN → Security List), libere entrada TCP **80** e **443** (origem 0.0.0.0/0).
4. Domínio grátis: crie um subdomínio em https://www.duckdns.org apontando para o **IP público** da VM.
5. Conecte por SSH e rode:
   ```
   git clone https://github.com/SrNikolasGitPort/STRIKE-SOCCER && cd STRIKE-SOCCER/deploy/oracle
   DOMAIN=seujogo.duckdns.org bash install.sh
   ```
   Para e-mail, acrescente `SMTP_HOST=smtp.gmail.com SMTP_USER=... SMTP_PASS=<senha de app> SMTP_FROM=...`.
6. Teste `https://seujogo.duckdns.org/health`. Depois coloque essa URL no secret `MASTER_SERVER_URL` do GitHub e gere a release.

Atualizar o servidor: `git pull && sudo docker compose up -d --build`.
Backup: copie o volume `strike_data` (contas e ranking) de vez em quando.
