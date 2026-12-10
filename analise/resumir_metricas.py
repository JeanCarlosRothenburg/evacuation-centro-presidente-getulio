"""Resumo das métricas por cenário a partir de results/execucoes.csv.

Uso: python3 resumir_metricas.py [caminho/execucoes.csv]
Gera metricas_resumo.csv e metricas_comparacoes.csv na mesma pasta do execucoes.csv.
Só usa a biblioteca padrão do Python 3.
"""

import csv
import math
import os
import statistics
import sys

ARQ = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..', 'results', 'execucoes.csv')
PASTA = os.path.dirname(os.path.abspath(ARQ))

# t de Student bicaudal 95%, gl = 1..30
T975 = [12.706, 4.303, 3.182, 2.776, 2.571, 2.447, 2.365, 2.306, 2.262, 2.228,
        2.201, 2.179, 2.160, 2.145, 2.131, 2.120, 2.110, 2.101, 2.093, 2.086,
        2.080, 2.074, 2.069, 2.064, 2.060, 2.056, 2.052, 2.048, 2.045, 2.042]


def t975(gl):
    return T975[gl - 1] if gl <= 30 else 1.960 + 2.4 / gl


def estat(x):
    n = len(x)
    if n == 0:
        return dict(n=0, media='', dp='', ic_inf='', ic_sup='', minimo='', maximo='')
    m = statistics.fmean(x)
    if n < 2:
        return dict(n=n, media=m, dp='', ic_inf='', ic_sup='', minimo=min(x), maximo=max(x))
    s = statistics.stdev(x)
    h = t975(n - 1) * s / math.sqrt(n)
    return dict(n=n, media=m, dp=s, ic_inf=m - h, ic_sup=m + h, minimo=min(x), maximo=max(x))


def wilson(k, n, z=1.96):
    if n == 0:
        return ('', '')
    p = k / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return (max(0.0, c - h), min(1.0, c + h))


with open(ARQ, newline='', encoding='utf-8') as f:
    linhas = list(csv.DictReader(f))

# Mesma configuração e semente rodada mais de uma vez: vale a última.
# Semente 0 (aleatória, só na interface) não é reproduzível e fica de fora.
por_exec = {}
ignoradas = 0
for r in linhas:
    r['n'] = int(r['n'])
    r['semente'] = int(r['semente'])
    r['nivel_inicial'] = float(r['nivel_inicial'])
    r['prop_presos'] = int(r['presos']) / r['n']
    if r['semente'] <= 0:
        ignoradas += 1
        continue
    por_exec[(r['criterio'], r['n'], r['nivel_inicial'], r['semente'])] = r
runs = list(por_exec.values())

METRICAS = ['T50_s', 'T90_s', 'T95_s', 'T100_s', 't_medio_s', 'evacuados', 'presos', 'prop_presos', 'presos_na_origem',
            'espera_media_s', 'perda_media_s', 'frac_desvio', 'parado_total_ciclos', 'pico_parados', 'tempo_execucao_s']
# T50/T90/T95 = -1 quando a fração não sai do Centro: fica fora da média e é contado à parte
NAO_ATINGIDO = {'T50_s', 'T90_s', 'T95_s', 'T100_s'}


def chave(r):
    return (r['criterio'], r['n'], r['nivel_inicial'])


def nome(c):
    return f'{c[0]}_{c[1]}_n{c[2]:g}'


grupos = {}
for r in runs:
    grupos.setdefault(chave(r), []).append(r)

saida = []
for c in sorted(grupos):
    g = grupos[c]
    k = sum(1 for r in g if int(r['presos']) > 0)
    lo, hi = wilson(k, len(g))
    for m in METRICAS:
        v = [float(r[m]) for r in g]
        nao = 0
        if m in NAO_ATINGIDO:
            nao = sum(1 for x in v if x < 0)
            v = [x for x in v if x >= 0]
        e = estat(v)
        saida.append(dict(cenario=nome(c), criterio=c[0], n_carros=c[1], nivel_inicial=c[2], execucoes=len(g),
                          metrica=m, **e, nao_atingido=nao))
    saida.append(dict(cenario=nome(c), criterio=c[0], n_carros=c[1], nivel_inicial=c[2], execucoes=len(g),
                      metrica='P_algum_preso', n=len(g), media=k / len(g), dp='', ic_inf=lo, ic_sup=hi,
                      minimo='', maximo='', nao_atingido=0))

campos = ['cenario', 'criterio', 'n_carros', 'nivel_inicial', 'execucoes', 'metrica', 'n', 'media', 'dp', 'ic_inf', 'ic_sup',
          'minimo', 'maximo', 'nao_atingido']
with open(os.path.join(PASTA, 'metricas_resumo.csv'), 'w', newline='', encoding='utf-8') as f:
    w = csv.DictWriter(f, fieldnames=campos)
    w.writeheader()
    w.writerows(saida)


# Comparações pareadas pela semente: Tempo - Distância e nível > 0 - nível 0
def pareado(a, b, rotulo):
    sa = {r['semente']: r for r in a}
    sb = {r['semente']: r for r in b}
    comum = sorted(set(sa) & set(sb))
    out = []
    for m in ['T50_s', 'T90_s', 'T95_s', 'T100_s', 't_medio_s', 'presos', 'perda_media_s', 'espera_media_s']:
        d = [float(sa[s][m]) - float(sb[s][m]) for s in comum
             if not (m in NAO_ATINGIDO and (float(sa[s][m]) < 0 or float(sb[s][m]) < 0))]
        e = estat(d)
        out.append(dict(comparacao=rotulo, metrica=m, pares=e['n'], dif_media=e['media'], dp=e['dp'],
                        ic_inf=e['ic_inf'], ic_sup=e['ic_sup']))
    return out


comp = []
for c in sorted(grupos):
    crit, n, niv = c
    if crit == 'tempo' and ('distancia', n, niv) in grupos:
        comp += pareado(grupos[c], grupos[('distancia', n, niv)], f'tempo - distancia ({n} carros, nível {niv:g})')
    if niv > 0 and (crit, n, 0.0) in grupos:
        comp += pareado(grupos[c], grupos[(crit, n, 0.0)], f'nível {niv:g} - nível 0 ({crit}, {n} carros)')

with open(os.path.join(PASTA, 'metricas_comparacoes.csv'), 'w', newline='', encoding='utf-8') as f:
    w = csv.DictWriter(f, fieldnames=['comparacao', 'metrica', 'pares', 'dif_media', 'dp', 'ic_inf', 'ic_sup'])
    w.writeheader()
    w.writerows(comp)


def fmt(x, d=1):
    return '' if x == '' else f'{x:.{d}f}'


print(f'{len(runs)} execuções em {len(grupos)} cenários' + (f' ({ignoradas} com semente 0 ignoradas)' if ignoradas else '') + '\n')
print('| Cenário | Exec. | T50 (s) | T90 (s) | T100 (s) | Presos (média) | Execuções com preso |')
print('|---|---|---|---|---|---|---|')
for c in sorted(grupos):
    g = grupos[c]
    lin = {s['metrica']: s for s in saida if s['cenario'] == nome(c)}

    def cel(m):
        s = lin[m]
        txt = fmt(s['media'])
        if s['n'] > 1:
            txt += f" ± {fmt(s['ic_sup'] - s['media'])}"
        if s.get('nao_atingido'):
            txt += f" ({s['nao_atingido']} não atingiu)"
        return txt

    p = lin['P_algum_preso']
    print(f"| {nome(c)} | {len(g)} | {cel('T50_s')} | {cel('T90_s')} | {cel('T100_s')} | {cel('presos')} | "
          f"{sum(1 for r in g if int(r['presos']) > 0)}/{len(g)} |")
print('\n± = meia-largura do IC 95% da média.')
print(f"Arquivos: {os.path.join(PASTA, 'metricas_resumo.csv')} e {os.path.join(PASTA, 'metricas_comparacoes.csv')}")
