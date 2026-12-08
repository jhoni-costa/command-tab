# Guia do repositório

O Command Tab é um seletor de janelas para macOS 13 ou posterior, escrito em Swift com SwiftUI, AppKit, Core Graphics e Application Services. A interface e a documentação usam português do Brasil.

## Onde trabalhar

| Arquivos em `Sources/CommandTab/` | Responsabilidade |
| --- | --- |
| `main.swift` e `SettingsView.swift` | Ciclo de vida, barra de menus, preferências, permissões e diagnóstico |
| `WindowPicker.swift` | Painel, navegação e ordem das janelas |
| `WindowRestorer.swift` e `TerminalTabs.swift` | Catálogo, agrupamento de abas do Terminal, restauração e confirmação do foco |
| `PickerShortcutMonitor.swift`, `SwitchMonitor.swift` e `AlternateHotKey.swift` | Atalhos do seletor, observação do seletor nativo e atalhos alternativos |

O pacote é configurado em `Resources/Info.plist` e montado por `scripts/build-app.sh`. O comportamento e o roteiro de testes estão em [docs/IMPLEMENTACAO.md](docs/IMPLEMENTACAO.md).

## Regras para mudanças

- Preserve uma entrada por janela independente. Agrupe abas do Terminal quando houver evidência de que pertencem à mesma janela. Títulos iguais, por si só, não identificam um grupo.
- Preserve as janelas minimizadas, inclusive quando o Safari reporta `AXDialog` com `AXMinimized` verdadeiro. Confirme o foco da janela escolhida antes de registrar sucesso.
- Mantenha as consultas do catálogo fora da thread principal e as atualizações do painel no ator principal. Descarte resultados de seleções canceladas.
- Limite o consumo de teclas ao atalho configurado e à navegação do painel aberto. Libere o monitor ou registro anterior ao pausar ou trocar de modo.
- Preserve o identificador do pacote e as chaves de preferências em mudanças comuns. Mantenha os títulos das janelas em memória.

## Compilação e validação

~~~sh
swift build
./scripts/build-app.sh
codesign --verify --strict 'dist/Command Tab.app'
~~~

O script gera `dist/Command Tab.app` com assinatura ad hoc por padrão. Use `COMMAND_TAB_SIGN_IDENTITY` para selecionar uma identidade instalada. `.build/` e `dist/` contêm artefatos gerados e ficam fora do Git.

Para mudanças no seletor, valide a navegação pelos atalhos, o cancelamento com **Esc** e a restauração da única janela minimizada do Safari. Para agrupamento, teste uma janela do Terminal com duas abas e duas janelas independentes, inclusive depois de minimizar. Para preferências, confirme que a escolha permanece após reabrir o app. Registre quais verificações rodaram na sessão gráfica.

Quando for solicitado a commitar, separe mudanças de comportamento, interface, documentação e versão conforme o conteúdo. Revise o diff de cada commit antes de gravá-lo.
