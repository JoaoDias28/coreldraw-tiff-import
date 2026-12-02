# Validação da extensão

## Estado de compatibilidade

| Ambiente | Verificação |
| --- | --- |
| macOS 27.2.1, Apple Silicon | Compilação do auxiliar Windows .NET Framework 4.8 e testes executáveis do motor Ghostscript |
| CorelDRAW 2019, Windows 10, 32 e 64 bits | API de destino e variantes identificadas na documentação. Teste no produto pendente |
| Windows 11 com uma versão recente do CorelDRAW | Teste no produto pendente |
| Windows com versões do CorelDRAW em paralelo | Deteção e instalação no mesmo equipamento pendentes de teste |
| Windows limpo, com ou sem VBA ou Ghostscript | Instalação, reparação e remoção pendentes de teste |
| Windows em ARM64 | Sem homologação |
| Exportações de produção do Photoshop | Comparação pendente. São necessários originais, TIFFs e o perfil e as opções usados pela equipa |

A camada de teste local em macOS executa o mesmo motor C# que será usado pelo auxiliar do Windows. O filtro de importação TIFF, a política de cor, a interface WinForms, as chamadas VBA e o espaço de trabalho têm de ser testados no CorelDRAW para Windows.

## Ensaios automatizados

`tests/run-renderer.sh /caminho/absoluto/gs --icc /caminho/cmyk.icc --large` usa Python 3 e .NET 10. As opções `--icc` e `--large` ativam o ensaio de configuração de perfil e os ensaios de formato grande. Os ensaios usam ficheiros sintéticos gerados no início da execução.

- PDF simples, PDF multipágina com extensão AI, nome português com espaços, CropBox, rotação, UserUnit e tamanhos mistos.
- Ordenação e renderização exclusiva das páginas selecionadas, verificação do cabeçalho TIFF CMYK com ICC a 300 ppp e criação de miniaturas.
- EPS com caixa delimitadora deslocada da origem, texto com fonte incorporada, acentos e símbolos, linhas finas, cores CMYK e RGB, gradiente, cor direta e transparência.
- Rejeição de PDF corrompido, PDF protegido por palavra-passe, fonte externa que o Ghostscript não consegue confirmar e conteúdo com extensão PDF falsa.
- Estimativas e saída raster para um cartaz de aproximadamente 2 × 1 m.
- `python3 tests/check-menu.py` verifica com `xsltproc` três formatos representativos da estrutura do menu, incluindo importação normal e reaplicação idempotente dos XSLT.

## Medições locais do Ghostscript

Execução em macOS Apple Silicon com Ghostscript 10.08.0, compilado a partir do código oficial verificado por SHA-256. A execução abaixo mede inspeção, renderização e escrita temporária. Os tempos são observações de uma execução com ficheiros sintéticos e não incluem CorelDRAW. [Versão e somas oficiais da Artifex](https://github.com/ArtifexSoftware/ghostpdl-downloads/releases/expanded_assets/gs10080)

| Operação | Tempo | Saída |
| --- | ---: | ---: |
| Inspeção de três páginas | 71 ms | — |
| Três miniaturas | 122 ms | Três PNG |
| Duas páginas selecionadas, TIFF LZW | 777 ms | 1 990 167 bytes |
| As mesmas páginas, TIFF sem compressão | 675 ms | 39 676 012 bytes |
| Cartaz de aproximadamente 2 × 1 m, LZW, uma thread | 8 001 ms | 13 113 456 bytes |
| Mesmo cartaz, LZW, duas threads | 7 988 ms | 13 113 456 bytes |

Para estas duas páginas, LZW poupou cerca de 95% do espaço em 102 ms adicionais. As duas opções de threads tiveram tempos semelhantes neste cartaz sintético. A compressão LZW e as duas threads permanecem como valores iniciais até se medir o fluxo completo da empresa.

## Aceitação no CorelDRAW para Windows

1. Em cada combinação candidata de Windows e CorelDRAW, testar um espaço de trabalho de origem e um personalizado, em português e inglês se disponíveis. Confirmar a entrada **Ficheiro > Importar como TIFF...**, a resposta sem documento, a importação normal **Ctrl+I** e o acesso com a política de macro em vigor. Repetir em duas versões instaladas em paralelo.
2. Exercitar seleção individual, todos, limpar, intervalos, passagem ao grupo seguinte de miniaturas, cancelamento e as três disposições. Usar um CDR com a zona de colocação ocupada, camadas bloqueadas, camada principal e objetos fora da página. Verificar a colocação em cada cenário e que o conteúdo anterior permanece nas mesmas coordenadas.
3. Medir a largura e altura dos bitmaps e das páginas novas, incluindo páginas rodadas e com escalas e unidades de documento diferentes. A diferença admissível antes do ajuste é de cerca de um píxel à resolução de saída. Confirmar incorporação ao reabrir o CDR após a limpeza do temporário. Testar **Ctrl+Z** com uma ação anterior, após sucesso e após falha do filtro na segunda imagem.
4. Num Windows limpo, testar instalação sem Ghostscript, com Ghostscript 32/64 bits, com descarga interrompida e com o assistente Artifex cancelado. Repetir com VBA ausente, Corel aberto, controlo de contas ativo e utilizador padrão. Confirmar conversão offline, reinstalação, atualização e desinstalação.
5. Usar arquivos reais do Illustrator e pares de originais/TIFFs da empresa. Registar a caixa escolhida, ppp, perfil CMYK, intenção de conversão, tratamento de transparência e método de antialiasing no Photoshop. Comparar dimensões, nitidez, amostras de cor, elementos finos, gradientes e fundos no mesmo perfil de visualização. Fazer prova de impressão para as referências de produção aprovadas.
6. Medir cinco importações a frio e a quente por ficheiro e registar a mediana, incluindo tempo desde a escolha do ficheiro até à conclusão no CorelDRAW, bytes temporários e memória de pico. Comparar com Photoshop e só alterar a compressão se a diferença no fluxo completo justificar o espaço adicional mantendo a fidelidade.
