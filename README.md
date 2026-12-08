# Command Tab

<img src="Resources/AppIcon.png" alt="Ícone do Command Tab" width="112" align="right">

**Alterne entre janelas no macOS com ⌘Tab ou ⌥Tab.** O Command Tab mostra uma faixa horizontal com as janelas de cada aplicativo e restaura a janela escolhida se ela estiver minimizada.

O app fica na barra de menus. Você pode ajustar o tamanho dos ícones de **64 a 128 pontos** em **Ajustes → Aparência**.

## Instalação local

Você precisa do **macOS 13 ou posterior** e do **Swift 5.10 ou posterior**, disponível no Xcode ou nas Command Line Tools.

~~~sh
./scripts/build-app.sh
open 'dist/Command Tab.app'
~~~

Na primeira abertura, conceda **Acessibilidade** nos Ajustes do Sistema. No macOS 27.0 a 27.2, procure **Controle do Dispositivo e Acesso a Dados** em **Privacidade e Segurança**. A janela de ajustes do Command Tab mostra o estado da permissão e do monitor de teclado.

## Como usar

| Ação | Atalho |
| --- | --- |
| Abrir o seletor e avançar | Segure **⌘** e pressione **Tab** |
| Voltar uma posição | **⇧Tab** com o seletor aberto |
| Navegar pela faixa | **←** ou **→** |
| Escolher a janela | Solte **⌘** ou clique no item |
| Cancelar | **Esc** |

Se **⌘Tab** continuar abrindo o seletor do macOS, escolha **⌥Tab · Seletor de janelas** em **Ajustes → Restauração**. Nesse modo, use **⌥** no lugar de **⌘**. Você também pode abrir o painel pelo item **Mostrar seletor de janelas…** na barra de menus.

## Solução de problemas

- **Permissão pendente após recompilar.** Encerre o app, remova a entrada antiga nos ajustes de Acessibilidade e adicione o pacote atual em `dist/Command Tab.app`. Se você tiver uma identidade de assinatura instalada, configure `COMMAND_TAB_SIGN_IDENTITY` antes de compilar.
- **Janela ausente ou abas separadas.** A lista depende dos elementos que o macOS e cada aplicativo expõem por Acessibilidade. A visibilidade pode variar entre Spaces. No Terminal da Apple, o seletor agrupa abas quando consegue associá-las à mesma janela.

O app usa os títulos das janelas em memória para montar o seletor. Ele não grava a tela nem envia dados pela rede.

## Desenvolvimento

O projeto usa SwiftUI e AppKit, com compilação pelo Swift Package Manager. Consulte o [guia do repositório](AGENTS.md) e a [documentação de implementação](docs/IMPLEMENTACAO.md).

## Licença

O Command Tab é distribuído sob a [licença MIT](LICENSE).
