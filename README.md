# Command Tab

Seletor de janelas para macOS. Mostra uma faixa horizontal com um item por janela, inclusive quando há várias do mesmo aplicativo ou quando a janela está minimizada. Cada item usa o ícone do aplicativo. O título aparece abaixo da janela selecionada, acompanhado de uma indicação se ela estiver minimizada.

## Compilar e abrir

Requisitos de execução: macOS 13 ou posterior. Para compilar, instale o Xcode ou as Command Line Tools com Swift 5.10 ou posterior.

```sh
./scripts/build-app.sh
open 'dist/Command Tab.app'
```

Encerre a versão anterior pelo ícone de janela na barra de menus antes de abrir a nova. Se o status estiver pendente, conceda **Acessibilidade** em **Privacidade e Segurança**. No macOS 27.0 a 27.2, a seção é chamada **Controle do Dispositivo e Acesso a Dados**.

## Usar o seletor

1. Abra duas janelas do Safari com **⌘N**, minimize uma com **⌘M** e passe para outro aplicativo.
2. Segure **⌘** e pressione **Tab** para abrir o painel **Alternar janela**. Continue tocando **Tab** para avançar ou use **⇧Tab** para voltar. As setas **←** e **→** também navegam pela faixa. Solte **⌘** para confirmar a janela selecionada. Você também pode clicar na janela ou pressionar **Esc** para cancelar.
3. Se o macOS mantiver o atalho **⌘Tab** no seletor nativo, escolha **⌥Tab · Seletor de janelas** em **Ajustes → Restauração**. O item **Mostrar seletor de janelas…** da barra de menus também abre o painel para seleção com o mouse.

Os modos de restauração anteriores continuam disponíveis em Ajustes. Na primeira abertura da **0.3.0**, o seletor de janelas é o padrão. Se você já tinha escolhido um dos modos alternativos, a preferência é preservada.

## Permissão pendente com a chave ativada

A assinatura local do pacote pode mudar após uma recompilação. Encerre o app, remova somente a entrada do Command Tab com **−** no painel de Acessibilidade e adicione novamente o pacote atual com **+**. Reabra o app e confira o status. Se tiver uma identidade de assinatura válida instalada, use a mesma nas próximas compilações definindo `COMMAND_TAB_SIGN_IDENTITY` ao executar o script.

Os títulos são usados apenas para montar a lista em memória. O app usa Acessibilidade e não captura a tela nem envia dados pela rede.

Veja as [regras e a arquitetura](docs/IMPLEMENTACAO.md).
