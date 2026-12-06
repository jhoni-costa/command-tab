# Implementação

## Seletor de janelas

- `WindowPicker.swift` apresenta uma faixa horizontal de ícones com o título da janela selecionada abaixo. A largura varia com o número de janelas e o espaço disponível na tela. O painel usa Liquid Glass no macOS 26 ou posterior quando compilado com um SDK compatível. Cada item corresponde a uma janela exposta pelo aplicativo por Acessibilidade. Janelas com subpapel `AXDialog`, como o Safari pode reportar após **⌘M**, também são incluídas quando `AXMinimized` é verdadeiro. A lista prioriza a janela atual e o histórico da sessão. A coleta roda fora da thread principal, e a interface descarta o resultado de consultas canceladas.
- No Terminal da Apple, o seletor agrupa as abas usando o grupo informado pela Acessibilidade. A última observação fica em memória para a janela minimizada. Quando o vínculo é ambíguo, as entradas permanecem separadas.
- `PickerShortcutMonitor.swift` tenta interceptar **⌘Tab** ou **⌥Tab** no início da fila da sessão. O filtro consome a combinação escolhida e as teclas usadas pelo painel enquanto ele está aberto. As demais teclas passam pelo sistema. Se o sistema reservar **⌘Tab** antes do filtro, **⌥Tab** e o menu ainda podem abrir o seletor.
- **Tab** e **⇧Tab** percorrem a lista, **Esc** cancela, e a liberação do modificador confirma. O usuário também pode escolher um item com o mouse. Se a lista estiver carregando ao soltar a tecla, a seleção é concluída quando chegar.
- Ao confirmar, `WindowRestorer.swift` solicita a saída do Dock, espera a janela ficar desminimizada e solicita foco. Só registra sucesso quando o aplicativo estiver ativo e Acessibilidade confirmar que a janela escolhida tem foco. A seleção usa a referência AX da janela, inclusive quando duas janelas pertencem ao mesmo aplicativo. O macOS determina se janelas de outros Spaces serão expostas e poderá limitar o foco ou a mudança de Space.
- Esta versão usa títulos e ícones locais. Miniaturas exigiriam captura de tela e autorização adicional.

## Modos de restauração anteriores

- O macOS apresenta o seletor e determina o aplicativo de destino. O monitor passivo acompanha **⌘Tab**, incluindo a navegação inversa com **Shift**, e aguarda a liberação de **Command**. Se o seletor consumir o evento de liberação, o monitor consulta o estado físico das duas teclas Command até ambas serem soltas.
- No modo **Ao ativar um aplicativo**, a notificação do `NSWorkspace` indica o destino da troca. Isso inclui o seletor nativo e o Dock. Uma ativação posterior cancela a tentativa anterior, e o aplicativo precisa estar ativo antes da restauração.
- No modo **Só pelo teclado**, a restauração exige que um aplicativo normal diferente do inicial esteja em primeiro plano. O monitor consulta o aplicativo ativo a cada 60 ms por até doze tentativas. Esse mesmo intervalo permite repetir a consulta quando as janelas ainda não foram expostas pela API de Acessibilidade. **Esc**, os comandos de ocultar e encerrar do seletor e cliques durante a troca cancelam a tentativa. Uma nova troca ou um clique durante a espera cancela a verificação pendente.
- A operação considera janelas padrão expostas pela API de Acessibilidade. Se alguma estiver desminimizada, a escolha de janela fica com o macOS. Se todas estiverem minimizadas, a janela principal tem prioridade quando disponível. A alternativa é a primeira janela padrão na ordem retornada pelo aplicativo.
- Aplicativos sem janelas padrão ou com estado de minimização indisponível são ignorados. A restauração atua sobre uma única janela existente.
- Os modos de restauração exigem Acessibilidade. Essa permissão também pode autorizar a escuta necessária ao monitor passivo, conforme a [explicação da equipe de suporte técnico da Apple](https://developer.apple.com/forums/thread/828052). O diagnóstico indica quando o sistema recusa a criação do monitor. Pausar desativa a observação e o registro do atalho.
- O atalho alternativo ativa o aplicativo normal usado mais recentemente, excluindo o aplicativo atual e o Command Tab. Quando o macOS confirma o foco, aplica a mesma regra de restauração. A memória dos aplicativos recentes e o último resultado do diagnóstico duram apenas durante a sessão.
- O teste nos Ajustes usa o mesmo fluxo do atalho alternativo e pode ser acionado com apenas Acessibilidade.

## Estrutura

1. `main.swift` inicia o AppKit e coordena o ciclo de vida, o menu, as permissões e a janela SwiftUI em `SettingsView.swift`.
2. `SwitchMonitor.swift` usa um [CGEventTap passivo](https://developer.apple.com/documentation/coregraphics/cgeventtapoptions), preserva os eventos do teclado e usa `NSWorkspace.frontmostApplication` para identificar o resultado da troca.
3. `WindowRestorer.swift` consulta o estado das janelas via Acessibilidade, limpa `AXMinimized` e solicita `AXRaise`. Antes da alteração, confere novamente se o destino continua em primeiro plano.
4. `AlternateHotKey.swift` registra a combinação escolhida com o Carbon Event Manager. `RecentApplications.swift` mantém a ordem de ativação via `NSWorkspace`.
5. `scripts/build-app.sh` compila com Swift Package Manager, monta o pacote e verifica a assinatura local. O `Info.plist` referencia `Resources/AppIcon.icns`, que reúne versões de 16 a 512 pontos em escalas normal e Retina. A imagem de origem está em `Resources/AppIcon.png`. O projeto usa frameworks do macOS e dispensa dependências externas.

A visibilidade em outros Spaces e em tela cheia segue o comportamento do macOS. A observação é passiva, portanto a associação ao atalho depende da mudança de aplicativo em primeiro plano dentro da janela de espera. Cláusulas de segurança da sessão ou aplicativos que exponham janelas de forma diferente podem impedir a restauração.

## Roteiro de validação manual

| Cenário | Resultado esperado |
| --- | --- |
| Minimizar a única janela do Safari com ⌘M e abrir o seletor | O Safari continua na faixa, marcado como minimizado |
| Abrir duas janelas do Safari, minimizar uma, abrir o seletor e escolher o item marcado como minimizada | A janela escolhida fica em primeiro plano |
| Usar ⇧Tab e soltar o modificador | A seleção percorre a lista no sentido inverso e confirma ao soltar |
| Usar Esc com o painel aberto | O painel fecha sem trocar de janela |
| Voltar com ⌘Tab a um aplicativo com uma única janela minimizada | A janela reaparece |
| Percorrer três aplicativos com ⌘Tab e ⌘⇧Tab | Só o aplicativo confirmado pode ter uma janela restaurada |
| Alternar para aplicativo com uma janela aberta e outra minimizada | A janela minimizada permanece no Dock |
| Alternar para aplicativo com várias janelas minimizadas | Apenas uma janela é restaurada |
| Alternar para aplicativo sem janelas | O aplicativo é ativado conforme o comportamento nativo |
| Pressionar Esc durante a troca | Nenhuma janela é restaurada |
| Alternar pelo Dock ou clicar em outra janela | No modo Só pelo teclado não há restauração. No modo Ao ativar um aplicativo, o app que assumiu o foco pode ter uma janela restaurada |
| Pausar ou revogar uma permissão | O atalho nativo funciona sem a restauração adicional |
| Retomar com as permissões concedidas | O menu volta a indicar Ativo e o primeiro cenário funciona novamente |
| Conceder Acessibilidade no modo ⌘Tab | Ajustes indica Acessibilidade concedida e tenta iniciar o monitor |
| Abrir os Ajustes do Sistema pelo Command Tab | A janela do Command Tab continua aberta em segundo plano |
| Clicar em Reabrir Command Tab | O processo relança o pacote em uso e mostra os Ajustes para checar o estado novamente |
| Escolher ⌃⌥Tab, com apenas Acessibilidade | A combinação fica ativa quando o registro é aceito pelo sistema |
| Reabrir depois de selecionar ⌃⌥Espaço | A escolha anterior é exibida e registrada novamente |
| Acionar o teste após minimizar a janela do app anterior | Ajustes mostra o resultado da ativação e da restauração |
