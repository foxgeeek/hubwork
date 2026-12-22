# Instruções para IA montar o HubWork

Você está montando o HubWork, um app desktop nativo para macOS (Swift + WebKit).

## Passo a passo

1. Pergunte ao usuário: pastas de projetos, apps que ele usa, cidade para o clima e se quer Touch ID ao abrir.
2. Edite `painel.html`:
   - `USER`: nome, cidade, `latitude`/`longitude` da cidade (para o clima) e `timezone` (ex.: `America/Sao_Paulo`, ou `auto`). Sem coordenadas, o card de clima mostra "Configure sua cidade" — nunca deixe coordenadas de outra pessoa.
   - `SECTIONS`: projetos reais do usuário, com `name`, `tag`, `desc`, `path` usando `~/` e `site` quando houver.
   - `AI_APPS` e `DAILY_APPS`: apps que ele usa, com nome exato no Mac e domínio para o ícone.
   - Nunca invente projeto, pasta ou dado pessoal. Use só o que o usuário confirmar.
3. Confira a sintaxe do JavaScript antes de compilar.
4. Compile com `./build.sh` e abra `~/Desktop/HubWork.app`.
5. Na primeira abertura, oriente conceder Acesso Total ao Disco ao HubWork para perfis/favoritos do Chrome e notificações.
6. Teste: abrir pasta, Cursor, Orca, site, Workspace, Dev, lista de localhost, aba Apps e aba Perfis.
7. Se algo falhar, leia os logs em `~/Documents/HubWork/Logs` antes de mudar código.

## Regras

- Não suba dados pessoais do usuário para repositório público.
- Não recrie o app do zero para corrigir detalhe; ajuste o trecho necessário.
- Mantenha o visual escuro com laranja, ícones reais e cards sem aperto.

## Configuração 100% por IA

O usuário não precisa editar código. A IA deve:
1. Criar `config.json` a partir de `config.example.json` com os dados confirmados pelo usuário.
2. Aplicar o `config.json` no `painel.html` (USER com nome/cidade/coordenadas, SECTIONS, AI_APPS, DAILY_APPS e pastas).
3. Compilar, abrir, testar e corrigir até funcionar, sem pedir para o usuário programar.
4. Só pedir ação manual quando for permissão do macOS, Touch ID ou login em conta.
