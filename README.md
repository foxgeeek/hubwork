# HubWork

![macOS](https://img.shields.io/badge/macOS-app%20nativo-000000?logo=apple)
![Swift](https://img.shields.io/badge/Swift-WebKit-F05138?logo=swift)
![IA](https://img.shields.io/badge/configur%C3%A1vel%20por-IA-eb7a3c)
![Windows e Linux](https://img.shields.io/badge/Windows%20%7C%20Linux-adapt%C3%A1vel-2563eb)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-22c55e)

`macos` · `swift` · `produtividade` · `central-de-trabalho` · `open-source` · `ia` · `claude` · `chatgpt` · `muse` · `windows` · `linux`

Sua central de trabalho montada pela sua IA: projetos, apps, perfis do Chrome, servidores localhost, notificações e resumo do dia num app desktop nativo. Nasceu no macOS (Swift + WebKit) e pode ser adaptada para Windows e Linux.

![HubWork em uso](docs/screenshots/hubwork-tour.gif)

![HubWork — projetos](docs/screenshots/hubwork-projetos-v2.png)

![HubWork — apps](docs/screenshots/hubwork-apps-v4.png)

## O que ele faz

- Cards de projetos com Pasta, Cursor, Orca, Site, Workspace e servidor Dev
- Botão Dev procura `package.json` com script `dev`, sobe o servidor e mostra Parar + abrir no Chrome
- Lista de servidores localhost rodando, com porta, atualizar e parar
- Aba de apps do dia a dia e apps de IA, com badges de notificação
- Perfis do Chrome com favoritos, busca e abertura no perfil certo
- Central de notificações com clique que abre o app ou o e-mail, resumo do dia, configurações e backup de preferências
- Status Git nos cards: branch e alterações pendentes
- Login opcional com Touch ID/senha do Mac

## Montar com uma IA

Baixe o repo e peça para sua IA seguir o [AGENTS.md](AGENTS.md): ela pergunta suas pastas/apps, preenche os dados e compila o app.

## Prompt pronto

Cole na sua IA (Claude, Muse ou ChatGPT):

```text
Baixe https://github.com/foxgeeek/hubwork, leia o AGENTS.md e monte meu HubWork 100% configurado. Pergunte minhas pastas, projetos, apps e cidade, preencha o config.json, compile o app no meu Mac, teste tudo e ajuste até funcionar. Não me peça para programar.
```

## Windows e Linux

O HubWork nasceu no macOS, mas a tela e o `config.json` são portáveis. Peça para sua IA adaptar a casca nativa com Tauri ou Electron seguindo [docs/windows-linux.md](docs/windows-linux.md).

## Como usar

O caminho recomendado é o prompt pronto acima: sua IA preenche tudo e compila pra você, sem você programar.

Se preferir montar na mão:

1. Edite os projetos de exemplo em `painel.html` (array `SECTIONS`) com suas pastas, e o objeto `USER` com seu nome, cidade e coordenadas do clima.
2. Compile o app:

```bash
./build.sh
open ~/Desktop/HubWork.app
```

3. Na primeira abertura, conceda Acesso Total ao Disco ao HubWork se quiser perfis/favoritos do Chrome e notificações.

## Personalização

- Projetos: array `SECTIONS` em `painel.html`
- Apps: arrays `AI_APPS` e `DAILY_APPS`
- Ícones e cores: clique no ícone do card e na bolinha de cor
- Preferências: botão Configurações dentro do app

## Notificações

- O sino lê notificações recentes dos apps de IA e do Google Chat direto do banco local do macOS, atualizando a cada 15 segundos sem recarregar a tela.
- E-mails não lidos do Gmail podem entrar na mesma central: sua IA consulta a caixa de entrada e grava `~/Documents/PainelProjetos/gmail-painel.json`; o painel mistura tudo em ordem de horário.
- Clicar numa notificação abre o app correspondente; num e-mail, abre a mensagem direto no Gmail.
- No modal dá para marcar como lida uma a uma ou limpar tudo. Clicar fora fecha. Essas marcações ficam só no app e não apagam nada no macOS nem no Gmail.
- Ler notificações e perfis do Chrome exige **Acesso Total ao Disco** (Ajustes do Sistema → Privacidade e Segurança → Acesso Total ao Disco).

## Permissão que não cai ao recompilar

Recompilar com assinatura ad-hoc muda a identidade do app e o macOS derruba o Acesso Total ao Disco. Para evitar:

1. No Acesso às Chaves, crie um certificado autoassinado de **Assinatura de Código** chamado `HubWork Local` (Assistente de Certificado → Criar um Certificado → Raiz autoassinada → Assinatura de Código).
2. O botão Recompilar passa a assinar com ele, com fallback ad-hoc.
3. Depois da primeira compilação assinada, remova e readicione o app no Acesso Total ao Disco uma única vez. Daí em diante, recompilar mantém a permissão.

Se importar um `.p12` gerado fora do Mac, ele precisa estar no formato legado (`openssl pkcs12 -export -legacy`), senão o macOS importa só o certificado, sem a chave privada, e o `codesign` responde `no identity found`. Com a chave importada, marque o certificado como **Sempre confiar** para Assinatura de Código; sem isso o erro é `this identity cannot be used for signing code`.

## Licença

MIT
