# Windows e Linux

O HubWork nasceu no macOS (Swift + WebKit), mas a tela (`painel.html`) e o `config.json` são portáveis.

## Como adaptar com uma IA

Peça para sua IA trocar só a casca nativa, mantendo tela e config:

- **Tauri** (recomendado): app leve para Windows, Linux e macOS, reaproveitando o HTML.
- **Electron**: mais pesado, porém mais simples para quem já usa Node.

A IA deve reimplementar a ponte nativa: abrir pasta, abrir editor, rodar `npm run dev`, listar portas localhost, abrir apps e ler perfis do Chrome.

Recursos exclusivos do Mac (Touch ID, notificações do sistema, Acesso Total ao Disco) precisam de equivalentes de cada sistema ou podem ficar de fora.
