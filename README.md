# Modelagem de Tráfego Baseada em Agentes para a Evacuação Veicular do Bairro Centro de Presidente Getúlio

Simulação baseada em agentes da evacuação de veículos do bairro Centro de Presidente Getúlio (SC) durante uma inundação. O modelo foi desenvolvido na plataforma GAMA, em GAML, com dados geográficos reais.

O agente `carro` instância aleatoriamente uma quantidade parametrizada `x` de indivíduos nos nós da rede viária internos aos limites do bairro Centro. Estes veículos calculam a rota de menor custo até a saída do bairro, considerando o critério de rota também parametrizado. Ao longo da simulação o nível da água progride e alaga as vias da rede viária, impedindo a passagem dos veículos. Veículos que ficam sem saída ou acabam em vias alagadas são considerados retidos e são removidos da simulação. A simulação é encerrada quando não existem mais carros se deslocando na rede viária.

O modelo compara diferentes cenários de evacuação veicular sob uma elevação rápida do nível da água para apoiar o planejamento da Defesa Civil de Presidente Getúlio, considerando os seguintes parâmetros: critério de escolha de rota (menor distância ou menor tempo); demanda (quantidade de veículos) e atraso no aviso (nível de água já elevado no início da evacuação). Os resultados têm caráter comparativo entre cenários, e não preditivo.

## Contexto

Presidente Getúlio é historicamente sujeita a eventos hidrológicos adversos. Destaca-se o episódio de enxurrada ocorrido em dezembro de 2020, cuja elevação súbita do Ribeirão Revólver provocou 18 fatalidades, 12 casos de ferimentos e deixou 171 desabrigados. Historicamente os prejuízos por eventos hidrológicos no município somam R$ 179 milhões em danos materiais e prejuízos econômicos. Segundo dados da Defesa Civil, das 56 vias mapeadas do município localizadas em áreas de risco de inundação, 38 estão no bairro Centro ou o atravessam.

## Como o modelo funciona

- A rede viária é um grafo direcionado com 318 nós e 700 vias, orientadas conforme o sentido real de circulação. Dos nós, 182 estão dentro do bairro e servem de origem aos veículos. As extremidades externas das vias que cruzam o limite do bairro formam 11 saídas.
- Cada veículo calcula, pelo algoritmo de Dijkstra, o caminho de menor custo até uma saída. No critério de distância, o custo é o comprimento da via; no de tempo, o comprimento dividido pela velocidade máxima, dada pelo atributo `maxspeed` do OpenStreetMap ou, na sua ausência, pela classe da via (`highway`), conforme definição dos autores apresentada na Tabela 1.
- A água é um nível global que parte da menor cota do terreno no bairro e sobe a cada ciclo. A cota mínima de cada via é amostrada no MDT a cada 10 m. A via fica em risco quando a água a alcança e alagada quando a lâmina chega a 0,30 m. O estado das vias só avança, pois o nível não diminui.
- Quando uma via alaga, só recalculam a rota os veículos cujo trecho restante passa por ela. O veículo sem rota seca até uma saída, ou que está sobre uma via que alagou, fica retido e bloqueia os de trás.
- Com a colisão ativa, cada veículo tem 4,5 m de comprimento, mantém folga mínima de 2 m do veículo da frente e reserva os cruzamentos (nós com três ou mais vizinhos) até ultrapassá-los.
- Cada ciclo corresponde a 1 s simulado. O veículo é evacuado ao deixar o bairro ou alcançar a saída, e a simulação termina quando nenhum veículo está em movimento.

**Tabela 1 – Velocidade máxima por tipo de via (`highway`), adotada quando a via não tem `maxspeed`**

| Tipo de via (`highway`) | Tipo de via (CTB) | Velocidade máxima (km/h) |
|---|---|---|
| `motorway` | Via de trânsito rápido | 80 |
| `trunk` | Via de trânsito rápido | 80 |
| `primary` | Via arterial | 60 |
| `secondary` | Via arterial | 60 |
| `tertiary` | Via coletora | 40 |
| `residential` | Via local | 30 |
| `unclassified` | Via local | 30 |
| `service` | Via local | 30 |
| Demais tipos | Via local | 30 |

Observação: a relação entre o tipo de via e a velocidade máxima tem como base a classificação das vias urbanas do Código de Trânsito Brasileiro (CTB, Lei nº 9.503/1997, art. 60) e as velocidades máximas que o art. 61, § 1º, inciso I, estabelece para cada classe onde não existe sinalização regulamentadora.

O nível único e horizontal da água não representa a hidrodinâmica real de um evento (escoamento, conectividade hidráulica, drenagem). A taxa padrão de 0,05 m por ciclo (3 m por minuto) é uma condição de estresse, próxima de uma enxurrada, escolhida a pedido da Defesa Civil para evidenciar os gargalos da rede viária.

## Requisitos

- [GAMA](https://gama-platform.org) 2025.6.4 (tag `2025.06.4` no GitHub da plataforma).
- Para os scripts de análise: Python 3. O `resumir_metricas.py` usa só a biblioteca padrão; o `analise_completa.py` requer `numpy`, `pandas` e `scipy`.

## Como executar

O GAMA só valida e executa modelos que fazem parte de um projeto do workspace. Abrir o `evacuation.gaml` diretamente pelo menu Arquivo > Abrir gera o erro `Xtext validation ... this.resource is null`. Por isso, importe a pasta inteira do projeto:

1. No painel **Models**, clique com o botão direito em **User models** e escolha **Import... > GAMA Project...**.
2. Em **Select root directory**, clique em **Browse...** e selecione a pasta `EvacuacaoPresidenteGetulio` (a pasta do projeto, não a pasta `models`).
3. Marque **Copy projects into workspace** e clique em **Finish**.
4. Em **User models > EvacuacaoPresidenteGetulio > models**, abra o `evacuation.gaml` e confira no painel **Validation** que não há erros.
5. Clique no experimento **main**, acima do código. Ajuste os parâmetros no painel da esquerda, se quiser, e clique em play.

O experimento `main` deve ser executado sempre pelo `evacuation.gaml`. Ele também aparece no `metricas_evacuacao.gaml`, por herança do `import`, mas ali a coleta de métricas fica ativa e a execução grava arquivos em `results/`, podendo sobrescrever os resultados dos experimentos.

O experimento `main` abre dois displays: `mapa`, em 3D, com o relevo, a água, os cursos d'água, as vias coloridas pelo estado (cinza livre, amarelo em risco, vermelho alagada) e os veículos; e `graficos`, com as curvas de evacuados, retidos, veículos no bairro e veículos parados por ciclo. Os monitores mostram, entre outros, os carros evacuados e presos, o nível da água e a quantidade de vias alagadas e em risco.

## Parâmetros

Parâmetros do experimento `main`, com os nomes exibidos no GAMA:

| Categoria | Parâmetro | Variável | Padrão | Descrição |
|---|---|---|---|---|
| Veículos | Critério da rota de evacuação | `criterio_rotulo` | Distância | Custo usado no cálculo da rota: Distância ou Tempo. |
| Veículos | Quantidade | `quantidade_veiculos` | 1 | Número de veículos, sorteados entre os nós internos do bairro. |
| Veículos | Carro 3D (obj) | `carro_3d` | desligado | Desenha os veículos com o modelo 3D de `includes/car/`. Desligado, cada veículo é uma caixa laranja, que fica vermelha quando o veículo está preso. |
| Veículos | Colisão entre carros | `colisao` | ligado | Ativa o espaçamento entre veículos e a reserva de cruzamentos. |
| Inundação | Nível inicial da água (m) | `nivel_inicial_agua` | 0,0 | Altura da água acima da menor cota do bairro no início da simulação. |
| Inundação | Elevação por ciclo (m) | `velocidade_subida` | 0,05 | Quanto o nível da água sobe a cada ciclo (1 s). |
| Simulação | Semente (0 = aleatória) | `semente` | 0 | Fixa o sorteio das origens. Com o mesmo valor, a execução se repete. |

Na visualização, os veículos são desenhados com 50 m de comprimento e as vias, os nós, os cursos d'água e os veículos ficam 3 m acima do terreno, apenas para serem visíveis na escala do bairro. O comprimento de 4,5 m usado nas filas e as cotas usadas no alagamento não mudam.

## Experimentos e métricas

O `metricas_evacuacao.gaml` importa o `evacuation.gaml` sem alterá-lo, coleta as métricas e define três experimentos batch, cada um com as sementes 1 a 30:

| Experimento | Critério | Veículos | Nível inicial (m) | Execuções |
|---|---|---|---|---|
| `base_200` | Distância e Tempo | 200 | 0 | 60 |
| `demanda_400` | Distância e Tempo | 400 | 0 | 60 |
| `aviso_tardio` | Distância | 200 | 1, 2 e 3 | 90 |

Cada execução grava em `results/` cinco arquivos identificados pela tag `<critério>_<veículos>_c_n<nível inicial>_<semente>` (por exemplo, `distancia_200_c_n0.0_1`):

- `carros_<tag>.csv`: origem, largada, saída, retenção, distâncias, tempos e tempo perdido de cada veículo;
- `serie_<tag>.csv`: série por ciclo do nível da água, das vias alagadas e em risco e dos veículos evacuados, presos e parados;
- `ruas_<tag>.csv`: estado final, cota mínima, ciclo de alagamento, carga e tempo parado em cada via;
- `saidas_<tag>.csv`: coordenadas das saídas do bairro;
- `resumo_<tag>.csv`: parâmetros e totais da execução.

Além disso, cada execução acrescenta uma linha a `results/execucoes.csv`, com T50, T90, T95 e T100 (tempo até a saída de 50%, 90%, 95% e 100% dos veículos evacuados), retidos, tempo médio perdido por interação entre veículos, pico de veículos parados e tempo de execução. Como as linhas são acrescentadas, repetir um experimento sem limpar esse arquivo duplica as execuções na análise.

Para resumir os resultados:

```bash
# médias, IC de 95% e comparações por cenário (gera metricas_resumo.csv e metricas_comparacoes.csv em results/)
python3 analise/resumir_metricas.py results/execucoes.csv

# análise completa (requer numpy, pandas e scipy)
python3 analise/analise_completa.py results <pasta de saída>
```

## Estrutura das pastas

```
EvacuacaoPresidenteGetulio/
├── models/
│   ├── evacuation.gaml           modelo e experimento main (interface gráfica)
│   └── metricas_evacuacao.gaml   coleta de métricas e experimentos batch
├── includes/
│   ├── roads/    rede viária: vias (edges) e nós (nodes)
│   ├── limits/   limite do bairro Centro e buffer de 500 m (extensão do ambiente)
│   ├── dem/      Modelo Digital de Terreno de 2,5 m (GeoTIFF)
│   ├── hydro/    cursos d'água e contorno usado para desenhar a água
│   └── car/      modelo 3D do veículo (OBJ/MTL)
├── results/      arquivos CSV gerados pelos experimentos batch
├── analise/      scripts Python de resumo e análise dos resultados
└── docs/img/     figuras dos resultados usadas neste README
```

Todas as camadas estão em SIRGAS 2000 / UTM 22S (EPSG:31982), e os caminhos nos modelos são relativos (`../includes`, `../results/`).

## Dados e créditos

- **Rede viária:** dados do [OpenStreetMap](https://www.openstreetmap.org/copyright), © colaboradores do OpenStreetMap, disponíveis sob a Open Database License (ODbL). Convertidos em grafo com a biblioteca OSMnx 2.1.1.
- **Limite do bairro Centro:** Instituto Brasileiro de Geografia e Estatística (IBGE), Censo Demográfico 2022, malha de bairros com atributos de Santa Catarina.
- **Relevo (MDT de 2,5 m) e hidrografia:** disponibilizados pelo Serviço Geológico do Brasil (SGB/CPRM), com a Carta de suscetibilidade a movimentos gravitacionais de massa e inundações do município de Presidente Getúlio (IPT, 2015).
- **Modelo 3D do veículo:** carro 7 do pacote [Low Poly Cars](https://www.cgtrader.com/free-3d-models/car/car/low-poly-cars-f915a6ed-4652-40d0-80bb-2c08cc02d2c3), de TreasureHunt (CGTrader), com carroceria vermelha e escala de 4,5 m.

As camadas foram recortadas pelo limite do bairro, acrescido de um buffer de 500 m, e processadas no QGIS.

## Resultados principais

Resultados de 210 execuções (7 cenários, sementes 1 a 30), com elevação da água de 0,05 m por ciclo:

- Com 200 veículos, a rota por tempo reduziu o tempo de saída do último veículo (T100) em 20,1 s e os veículos retidos de 2,2% para 1,2%.
- Com 400 veículos, a rota por tempo elevou os retidos de 5,4% para 9,9%, pois concentrou o tráfego em trechos da Rua Curt Hering interditados durante o deslocamento. Com demanda elevada, a rota mais rápida deixou de ser a mais segura.
- O aviso tardio afetou mais a segurança do que a rapidez: com a água 1, 2 e 3 m acima do nível inicial na partida, os retidos subiram de 2,2% para 3,2%, 11,2% e 16,1%.
- Os 3.873 retidos ocorreram em 30 vias, e oito delas concentraram 81,1% do total, sendo prioritárias para monitoramento, sinalização e interdição preventiva.

![Curvas de evacuação e de alagamento, tempos de evacuação e veículos retidos por cenário](docs/img/resultados_graficos.png)

*Acima, curvas de evacuação nos critérios de distância e de tempo e avanço do alagamento da rede viária, com 200 e 400 veículos (média de 30 execuções e faixa de 95% das execuções). Abaixo, tempos de evacuação (T50, T90 e T100) e proporção de veículos retidos por cenário (média e IC de 95%); x/30 indica em quantas execuções o T90 foi atingido.*

![Nível da água para interdição de cada via e locais onde os veículos ficaram retidos nas 210 execuções](docs/img/figura_4_mapa_alagamento_retidos.png)

*Nível da água para interdição de cada via e locais onde os veículos ficaram retidos nas 210 execuções.*

## Autoria

- Jean Carlos Rothenburg
- Walisson Pereira Santos

Desenvolvido em parceria com a Defesa Civil de Presidente Getúlio.

## Licença

- **Código** (`models/` e `analise/`): licença MIT, conforme o arquivo [LICENSE](LICENSE).
- **Rede viária** (`includes/roads/`): © colaboradores do [OpenStreetMap](https://www.openstreetmap.org/copyright), sob a [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1-0/).
- **Limite do bairro** (`includes/limits/`): IBGE, uso livre com citação da fonte.
- **Relevo e hidrografia** (`includes/dem/` e `includes/hydro/`): SGB/CPRM, uso com citação da fonte.
- **Modelo 3D do veículo** (`includes/car/`): Royalty Free License do CGTrader. O arquivo não acompanha o repositório.
