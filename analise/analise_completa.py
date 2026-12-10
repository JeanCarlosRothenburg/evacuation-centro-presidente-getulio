# Análise completa das execuções (mesma usada no estudo piloto de métricas).
# Uso: python3 analise_completa.py <pasta results> <pasta de saída>  (requer numpy, pandas e scipy)
import glob, json, math, os, sys, heapq
from collections import defaultdict
import numpy as np
import pandas as pd
from scipy import stats

R = sys.argv[1]
OUT = sys.argv[2]
os.makedirs(OUT, exist_ok=True)
Z95 = stats.norm.ppf(0.975)


def tcrit(n, conf=0.95):
    return stats.t.ppf(1 - (1 - conf) / 2, n - 1)


def ci_mean(x):
    x = np.asarray([v for v in x if v is not None and not (isinstance(v, float) and math.isnan(v))], float)
    n = len(x)
    if n < 2:
        return dict(n=n, media=float(x.mean()) if n else float('nan'), dp=float('nan'), ic_lo=float('nan'), ic_hi=float('nan'), cv=float('nan'), meia=float('nan'))
    m, s = x.mean(), x.std(ddof=1)
    h = tcrit(n) * s / math.sqrt(n)
    return dict(n=n, media=float(m), dp=float(s), ic_lo=float(m - h), ic_hi=float(m + h), cv=float(s / m) if m else float('nan'), meia=float(h))


def n_req(x, rel):
    """Menor n com meia-largura t_{n-1} s / sqrt(n) <= rel * |media| (IC 95%)."""
    x = np.asarray(x, float)
    m, s = x.mean(), x.std(ddof=1)
    if m == 0 or s == 0:
        return 2
    for n in range(2, 100000):
        if tcrit(n) * s / math.sqrt(n) <= rel * abs(m):
            return n
    return None


def n_req_abs(x, h):
    x = np.asarray(x, float)
    s = x.std(ddof=1)
    if s == 0:
        return 2
    for n in range(2, 100000):
        if tcrit(n) * s / math.sqrt(n) <= h:
            return n
    return None


def wilson(k, n, z=Z95):
    if n == 0:
        return (float('nan'), float('nan'))
    p = k / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return (c - h, c + h)


def ler_ruas(path):
    rows = []
    with open(path) as f:
        cab = f.readline().strip().split(',')
        for line in f:
            p = line.rstrip('\n').split(',')
            if len(p) > 13:
                p = p[:6] + [';'.join(p[6:len(p) - 6])] + p[len(p) - 6:]
            rows.append(p)
    df = pd.DataFrame(rows, columns=cab)
    for c in ['id', 'ciclo_alagamento', 'carga', 'parado_ciclos']:
        df[c] = df[c].astype(int)
    for c in ['x1', 'y1', 'x2', 'y2', 'comprimento', 'vmax', 'cota_minima']:
        df[c] = df[c].astype(float)
    return df


key = lambda x, y: (round(float(x), 3), round(float(y), 3))

runs, cars_all, curvas = [], [], defaultdict(list)
saida_uso = defaultdict(lambda: defaultdict(list))
via_carga, via_parado = defaultdict(list), defaultdict(list)
ruas_ref = saidas_ref = None
custo = []
alag_check = []
vazoes = []

for f in sorted(glob.glob(os.path.join(R, 'resumo_*.csv'))):
    tag = os.path.basename(f)[len('resumo_'):-4]
    res = pd.read_csv(f).iloc[0]
    if not bool(res['coleta']):
        custo.append(dict(tag=tag, semente=int(res['semente']), coleta=False, t_total_ms=float(res['t_total_ms']), t_init_ms=float(res['t_init_ms']),
                          ciclos=int(res['ciclos']), presos=int(res['presos'])))
        continue
    car = pd.read_csv(os.path.join(R, f'carros_{tag}.csv'))
    ser = pd.read_csv(os.path.join(R, f'serie_{tag}.csv'))
    rua = ler_ruas(os.path.join(R, f'ruas_{tag}.csv'))
    sai = pd.read_csv(os.path.join(R, f'saidas_{tag}.csv'))
    crit, N, sem, niv = res['criterio'], int(res['n']), int(res['semente']), float(res['nivel_inicial'])
    cen = f'{crit}_{N}_n{niv:g}'
    if ruas_ref is None and niv == 0:
        ruas_ref, saidas_ref, nivel0_ref, sub_ref, lam_ref = rua, sai, float(res['nivel_ciclo0']), float(res['subida']), float(res['lamina'])
    # tempo de alagamento previsto pela cota (checagem)
    r_, n0 = float(res['subida']), float(res['nivel_ciclo0'])
    cm = rua.cota_minima.where(rua.cota_minima < 1e300, np.nan)
    prev = np.ceil((cm + float(res['lamina']) - n0) / r_ - 1e-9).clip(lower=0)
    obs = rua.ciclo_alagamento
    m_ = obs >= 0
    alag_check.append(dict(tag=tag, n_alag=int(m_.sum()), difs=int((prev[m_] != obs[m_]).sum()), sem_cota=int(cm.isna().sum())))

    ev = car[car.saida >= 0].copy()
    t_ev = np.sort(ev.saida.values)

    def tp(p):
        k = math.ceil(p * N)
        return float(t_ev[k - 1]) if len(t_ev) >= k else float('nan')

    def tp_ev(p):
        if len(t_ev) == 0:
            return float('nan')
        k = max(1, math.ceil(p * len(t_ev)))
        return float(t_ev[k - 1])

    W = ev.largada - 1
    perda = ev.perda_s
    rer = ev.n_rec > 0
    razao = ev.dist_m / ev.lin0_m.replace(0, np.nan)
    na = ser[['ciclo', 'evacuados']].copy()
    na['frac'] = na.evacuados / N
    curvas[cen].append(na.set_index('ciclo').frac)
    sai_pts = [key(x, y) for x, y in zip(sai.x, sai.y)]
    cont = defaultdict(int)
    for x, y in zip(ev.dest_x, ev.dest_y):
        cont[key(x, y)] += 1
    for i, p in enumerate(sai_pts):
        saida_uso[cen][i].append(cont.get(p, 0) / N)
    for rid, cg, pdd in zip(rua.id, rua.carga, rua.parado_ciclos):
        via_carga[(cen, rid)].append(cg)
        via_parado[(cen, rid)].append(pdd)
    # vazao maxima por saida (janela de 60 s) e media no periodo ativo
    vz = []
    for (dx, dy), gq in ev.groupby([ev.dest_x.round(3), ev.dest_y.round(3)]):
        ts = np.sort(gq.saida.values)
        j = 0; mx60 = 0
        for i in range(len(ts)):
            while ts[i] - ts[j] >= 60:
                j += 1
            mx60 = max(mx60, i - j + 1)
        vz.append(dict(cenario=cen, semente=sem, dest_x=dx, dest_y=dy, n=len(ts), pico_60s=int(mx60), vph_pico=mx60 * 60.0,
                       vph_medio=(len(ts) - 1) / (ts[-1] - ts[0]) * 3600.0 if len(ts) > 1 and ts[-1] > ts[0] else float('nan')))
    vazoes.extend(vz)
    car = car.assign(cenario=cen, criterio=crit, N=N, semente=sem, nivel=niv)
    cars_all.append(car)
    pres = car[car.preso == 1]
    runs.append(dict(
        cenario=cen, criterio=crit, N=N, semente=sem, nivel=niv,
        ciclo_fim=int(res['ciclo_fim']), evacuados=int(res['evacuados']), presos=int(res['presos']),
        prop_presos=int(res['presos']) / N, algum_preso=int(res['presos']) > 0,
        presos_na_origem=int((pres.preso_na_via == 0).sum()), presos_na_via=int((pres.preso_na_via == 1).sum()),
        T50=tp(0.5), T90=tp(0.9), T95=tp(0.95), T100=float(t_ev.max()) if len(t_ev) else float('nan'),
        T90_ev=tp_ev(0.9), T95_ev=tp_ev(0.95),
        t_medio=float(ev.saida.mean()), espera_media=float(W.mean()), espera_max=float(W.max()),
        livre_medio=float(ev.livre_real_s.mean()), perda_media=float(perda.mean()), perda_p90=float(np.percentile(perda, 90)),
        frac_perda=float((W.sum() + perda.sum()) / ev.saida.sum()),
        frac_desvio=float(rer.mean()), razao_desvio_med=float(razao[rer].median()) if rer.any() else float('nan'),
        extra_desvio_med=float((ev.dist_m - ev.lin0_m)[rer].median()) if rer.any() else float('nan'),
        parado_total=int(car.parado_ciclos.sum()), parado_medio=float(car.parado_ciclos.mean()),
        expo_risco_total=int(car.risco_ciclos.sum()), frac_expostos_risco=float((car.risco_ciclos > 0).mean()),
        frac_molhados=float((car.molhado_ciclos > 0).mean()), prof_max=float(car.prof_max_m.max()),
        vel_media_frota=float(ser.vel_media[ser.andando + ser.parados > 0].mean()),
        pico_parados=int(ser.parados.max()), pico_aguardando_c1=int(ser.aguardando.iloc[1]) if len(ser) > 1 else 0,
        t_init_ms=float(res['t_init_ms']), t_sorteio_ms=float(res['t_sorteio_ms']), t_total_ms=float(res['t_total_ms']),
        coleta_ms=float(res['custo_coleta_ms']), ciclos=int(res['ciclos']), coleta_ms_ciclo=float(ser.coleta_ms.iloc[1:].mean()),
        ident_max=float((ev.saida - (W + ev.livre_real_s + perda + 1)).abs().max()),
    ))
    if int(res['semente']) <= 6 and crit == 'distancia' and N == 200 and niv == 0:
        custo.append(dict(tag=tag, semente=sem, coleta=True, t_total_ms=float(res['t_total_ms']), t_init_ms=float(res['t_init_ms']), ciclos=int(res['ciclos']), presos=int(res['presos'])))

df = pd.DataFrame(runs)
df.to_csv(os.path.join(OUT, 'runs.csv'), index=False)
cars = pd.concat(cars_all, ignore_index=True)
cars.to_csv(os.path.join(OUT, 'carros_todos.csv'), index=False)

metricas = ['ciclo_fim', 'T50', 'T90', 'T95', 'T100', 'T90_ev', 'T95_ev', 't_medio', 'presos', 'prop_presos', 'presos_na_origem', 'presos_na_via',
            'espera_media', 'espera_max', 'livre_medio', 'perda_media', 'perda_p90', 'frac_perda', 'frac_desvio', 'razao_desvio_med', 'extra_desvio_med',
            'parado_total', 'parado_medio', 'expo_risco_total', 'frac_expostos_risco', 'frac_molhados', 'prof_max', 'vel_media_frota', 'pico_parados',
            't_init_ms', 't_sorteio_ms', 't_total_ms', 'coleta_ms', 'coleta_ms_ciclo', 'ident_max']
resumo = {}
for cen, g in df.groupby('cenario'):
    d = {'n_runs': int(len(g))}
    for m in metricas:
        x = g[m].dropna().values
        if len(x) == 0:
            d[m] = dict(n=0, nan=int(g[m].isna().sum()))
            continue
        d[m] = ci_mean(x)
        d[m].update(min=float(np.min(x)), max=float(np.max(x)), mediana=float(np.median(x)), nan=int(g[m].isna().sum()))
        if len(x) > 2:
            d[m]['n_req_5pct'] = n_req(x, 0.05)
            d[m]['n_req_10pct'] = n_req(x, 0.10)
    k = int(g.algum_preso.sum()); n = len(g)
    d['P_algum_preso'] = dict(k=k, n=n, p=k / n, wilson=wilson(k, n))
    k90 = int(g.T90.isna().sum())
    d['P_T90_nao_atingido'] = dict(k=k90, n=n, p=k90 / n, wilson=wilson(k90, n))
    # sobredispersao de presos em relacao a binomial
    N = int(g.N.iloc[0]); p = g.presos.sum() / (N * n)
    var_obs = g.presos.var(ddof=1); var_bin = N * p * (1 - p)
    d['dispersao_presos'] = dict(p_pool=float(p), var_obs=float(var_obs), var_binomial=float(var_bin), razao=float(var_obs / var_bin) if var_bin > 0 else None,
                                 p_qui2=float(1 - stats.chi2.cdf((n - 1) * var_obs / var_bin, n - 1)) if var_bin > 0 else None)
    # n para estimar a proporcao de presos com meia-largura h (normal, var observada)
    d['n_req_prop_presos_h0.005'] = n_req_abs(g.prop_presos.values, 0.005)
    d['n_req_prop_presos_h0.01'] = n_req_abs(g.prop_presos.values, 0.01)
    resumo[cen] = d


def pareado(a, b, ms):
    comum = a.index.intersection(b.index)
    pr = {}
    for m in ms:
        x, y = a.loc[comum, m], b.loc[comum, m]
        ok = ~(x.isna() | y.isna())
        x, y = x[ok].values.astype(float), y[ok].values.astype(float)
        if len(x) < 3:
            continue
        dlt = x - y
        sd_par = dlt.std(ddof=1)
        sd_ind = math.sqrt(x.var(ddof=1) + y.var(ddof=1))
        tt = stats.ttest_rel(x, y) if sd_par > 0 else None
        try:
            w = stats.wilcoxon(x, y) if np.any(dlt != 0) else None
        except ValueError:
            w = None
        ti = stats.ttest_ind(x, y, equal_var=False) if (x.std() > 0 or y.std() > 0) else None
        pr[m] = dict(n=int(len(dlt)), media_a=float(x.mean()), media_b=float(y.mean()), dif_media=float(dlt.mean()), ic=ci_mean(dlt),
                     sd_pareado=float(sd_par), sd_independente=float(sd_ind),
                     meia_ic_pareado=float(tcrit(len(dlt)) * sd_par / math.sqrt(len(dlt))),
                     meia_ic_indep=float(tcrit(len(dlt)) * sd_ind / math.sqrt(len(dlt))),
                     reducao_var=float(1 - (sd_par ** 2) / (sd_ind ** 2)) if sd_ind > 0 else None,
                     corr=float(np.corrcoef(x, y)[0, 1]) if x.std() > 0 and y.std() > 0 else None,
                     p_t=float(tt.pvalue) if tt is not None else None, p_wilcoxon=float(w.pvalue) if w is not None else None,
                     p_t_indep=float(ti.pvalue) if ti is not None else None)
    return pr


MS = ['T50', 'T90', 'T95', 'T100', 'ciclo_fim', 't_medio', 'presos', 'perda_media', 'espera_media', 'parado_total', 'frac_desvio']
pares = {}
for N in sorted(df.N.unique()):
    a = df[(df.N == N) & (df.criterio == 'distancia') & (df.nivel == 0)].set_index('semente')
    b = df[(df.N == N) & (df.criterio == 'tempo') & (df.nivel == 0)].set_index('semente')
    if len(a) and len(b):
        pares[f'dist_vs_tempo_{N}'] = pareado(a, b, MS)
base = df[(df.N == 200) & (df.criterio == 'distancia') & (df.nivel == 0)].set_index('semente')
for niv in sorted(df.nivel.unique()):
    if niv == 0:
        continue
    b = df[(df.N == 200) & (df.criterio == 'distancia') & (df.nivel == niv)].set_index('semente')
    if len(b):
        pares[f'nivel{niv:g}_vs_0'] = pareado(b, base, MS)

curv_out = {}
for cen, lst in curvas.items():
    mx = max(s.index.max() for s in lst)
    M = np.vstack([s.reindex(range(0, mx + 1)).ffill().values for s in lst])
    curv_out[cen] = dict(ciclo=list(range(0, mx + 1)), media=M.mean(0).tolist(), p025=np.percentile(M, 2.5, 0).tolist(), p975=np.percentile(M, 97.5, 0).tolist(),
                         n=len(lst))

# Isolamento: nivel em que cada no perde a ultima rota seca ate uma saida (caminho de gargalo maximo)
rua = ruas_ref
INF = float('inf')
nivel_alag = {int(r.id): (float(r.cota_minima) + lam_ref if float(r.cota_minima) < 1e300 else INF) for r in rua.itertuples()}
adj_rev = defaultdict(list)
for r in rua.itertuples():
    u, v = key(r.x1, r.y1), key(r.x2, r.y2)
    adj_rev[v].append((u, nivel_alag[int(r.id)]))
saidas_k = [key(x, y) for x, y in zip(saidas_ref.x, saidas_ref.y)]
best = defaultdict(lambda: -INF)
pq = []
for s in saidas_k:
    best[s] = INF
    heapq.heappush(pq, (-INF, s))
while pq:
    nb, v = heapq.heappop(pq)
    b = -nb
    if b < best[v]:
        continue
    for u, L in adj_rev[v]:
        c = min(b, L)
        if c > best[u]:
            best[u] = c
            heapq.heappush(pq, (-c, u))


def ciclo_de_nivel(L, n0=nivel0_ref, r=sub_ref):
    if L == INF:
        return INF
    return max(0, math.ceil((L - n0) / r - 1e-9))


origens = sorted({key(x, y) for x, y in zip(cars.x0, cars.y0)})
iso_nivel = {o: best[o] for o in origens}
iso_ciclo = {o: ciclo_de_nivel(iso_nivel[o]) for o in origens}
nos_df = pd.DataFrame([dict(x=o[0], y=o[1], nivel_isolamento=iso_nivel[o], ciclo_isolamento=iso_ciclo[o],
                            folga_nivel_m=iso_nivel[o] - (nivel0_ref - sub_ref)) for o in origens])
# P(preso) por no de origem (cenario base distancia 200)
cb = cars[(cars.criterio == 'distancia') & (cars.N == 200) & (cars.nivel == 0)]
g = cb.groupby([cb.x0.round(3), cb.y0.round(3)]).agg(n=('preso', 'size'), presos=('preso', 'sum'), t_med=('saida', lambda s: float(s[s >= 0].mean()) if (s >= 0).any() else float('nan')))
g = g.reset_index().rename(columns={'x0': 'x', 'y0': 'y'})
nos_df = nos_df.merge(g, on=['x', 'y'], how='left')
nos_df['p_preso'] = nos_df.presos / nos_df.n
nos_df['folga_s'] = nos_df.ciclo_isolamento - nos_df.t_med
nos_df.to_csv(os.path.join(OUT, 'isolamento_nos.csv'), index=False)

iso_vals = np.array([iso_ciclo[o] for o in origens], float)
mx = int(df.ciclo_fim.max()) + 80
A = [(t, float((iso_vals > t).mean())) for t in range(0, mx)]
fl = np.array([ciclo_de_nivel(nivel_alag[int(i)]) for i in rua.id], float)
frac_alag = [(t, float((fl <= t).mean())) for t in range(0, mx)]

cars['iso_ciclo'] = [ciclo_de_nivel(iso_nivel.get(key(x, y), float('nan')), n0=nivel0_ref + nv) for x, y, nv in zip(cars.x0, cars.y0, cars.nivel)]
cars['iso_nivel'] = [iso_nivel.get(key(x, y), float('nan')) for x, y in zip(cars.x0, cars.y0)]
ev_all = cars[cars.saida >= 0]
pr_all = cars[cars.preso == 1]
cmp_iso = {}
for cen, gg in cars.groupby('cenario'):
    e = gg[gg.saida >= 0]; p = gg[gg.preso == 1]
    cmp_iso[cen] = dict(presos=int(len(p)), presos_iso_mediana=float(p.iso_ciclo.median()) if len(p) else None,
                        presos_ciclo_preso_mediana=float(p.ciclo_preso.median()) if len(p) else None,
                        presos_isolados_antes_de_preso=float((p.iso_ciclo <= p.ciclo_preso).mean()) if len(p) else None,
                        evac_iso_mediana=float(e.iso_ciclo.median()),
                        evac_folga_mediana=float((e.iso_ciclo - e.saida).median()),
                        evac_folga_negativa=float((e.iso_ciclo - e.saida < 0).mean()),
                        presos_na_origem=int((p.preso_na_via == 0).sum()))
# P(preso) por faixa de tempo de isolamento da origem
faixas = [0, 30, 60, 90, 120, 150, 200, 300, 10 ** 9]
pfx = {}
for cen, gg in cars.groupby('cenario'):
    h = pd.cut(gg.iso_ciclo.replace(INF, 10 ** 8), faixas, right=False)
    t = gg.groupby(h, observed=True).preso.agg(['size', 'sum'])
    pfx[cen] = [dict(faixa=str(i), n=int(r['size']), presos=int(r['sum']), p=float(r['sum'] / r['size']), wilson=wilson(int(r['sum']), int(r['size']))) for i, r in t.iterrows()]

vias = []
for (cen, rid), lst in via_carga.items():
    r = rua[rua.id == rid].iloc[0]
    vias.append(dict(cenario=cen, id=rid, carga_media=float(np.mean(lst)), parado_medio=float(np.mean(via_parado[(cen, rid)])),
                     ciclo_alag=ciclo_de_nivel(nivel_alag[rid]), highway=r.highway, comprimento=float(r.comprimento), cota=float(r.cota_minima),
                     x1=r.x1, y1=r.y1, x2=r.x2, y2=r.y2))
vias = pd.DataFrame(vias)
vias.to_csv(os.path.join(OUT, 'vias.csv'), index=False)
top_vias = {}
for cen, gg in vias.groupby('cenario'):
    tot = gg.parado_medio.sum()
    s = gg.sort_values('parado_medio', ascending=False)
    top_vias[cen] = dict(total_parado=float(tot), top5_frac=float(s.parado_medio.head(5).sum() / tot) if tot else None,
                         top10_frac=float(s.parado_medio.head(10).sum() / tot) if tot else None,
                         top=s.head(8)[['id', 'carga_media', 'parado_medio', 'ciclo_alag', 'highway', 'comprimento']].to_dict('records'))

uso = {}
for cen, d in saida_uso.items():
    uso[cen] = {i: dict(media=float(np.mean(v)), dp=float(np.std(v, ddof=1)) if len(v) > 1 else None) for i, v in d.items()}

# custo da coleta (pareado por semente)
cst = pd.DataFrame(custo)
custo_out = None
if len(cst) and (~cst.coleta).any():
    a = cst[cst.coleta].set_index('semente'); b = cst[~cst.coleta].set_index('semente')
    comum = a.index.intersection(b.index)
    d_ = (a.loc[comum, 't_total_ms'] - b.loc[comum, 't_total_ms']).values
    custo_out = dict(n=int(len(comum)), com=float(a.loc[comum, 't_total_ms'].mean()), sem=float(b.loc[comum, 't_total_ms'].mean()),
                     dif=ci_mean(d_), dif_rel=float(d_.mean() / b.loc[comum, 't_total_ms'].mean()),
                     init_com=float(a.loc[comum, 't_init_ms'].mean()), init_sem=float(b.loc[comum, 't_init_ms'].mean()),
                     ciclos_com=float(a.loc[comum, 'ciclos'].mean()), ciclos_sem=float(b.loc[comum, 'ciclos'].mean()),
                     presos_iguais=bool((a.loc[comum, 'presos'].values == b.loc[comum, 'presos'].values).all()))

vz = pd.DataFrame(vazoes)
vz.to_csv(os.path.join(OUT, 'vazoes_saidas.csv'), index=False)
vazao_out = {}
for cen, gq in vz.groupby('cenario'):
    gq2 = gq.groupby(['dest_x', 'dest_y']).agg(n_med=('n', 'mean'), vph_pico_med=('vph_pico', 'mean'), vph_pico_max=('vph_pico', 'max'), vph_medio=('vph_medio', 'mean')).reset_index()
    vazao_out[cen] = gq2.sort_values('n_med', ascending=False).to_dict('records')
sem_cota = rua[rua.cota_minima >= 1e300]
orig_set = set(origens)
sem_cota_info = [dict(id=int(r.id), comprimento=float(r.comprimento), highway=r.highway, p1_no_centro=key(r.x1, r.y1) in orig_set, p2_no_centro=key(r.x2, r.y2) in orig_set,
                      p1=(r.x1, r.y1), p2=(r.x2, r.y2), p1_saida=key(r.x1, r.y1) in set(saidas_k), p2_saida=key(r.x2, r.y2) in set(saidas_k)) for r in sem_cota.itertuples()]
json.dump(dict(vazao=vazao_out, sem_cota=sem_cota_info, resumo=resumo, pares=pares, curvas=curv_out, disponivel=A, frac_alagadas=frac_alag, iso=cmp_iso, p_preso_faixa_iso=pfx,
               uso_saidas=uso, top_vias=top_vias, custo=custo_out, alag_check=alag_check[:3], alag_check_total=int(sum(a['difs'] for a in alag_check)),
               iso_quantis=dict(min=float(iso_vals[np.isfinite(iso_vals)].min()), p10=float(np.percentile(iso_vals, 10)), mediana=float(np.median(iso_vals)),
                                p90=float(np.percentile(iso_vals[np.isfinite(iso_vals)], 90)), max=float(iso_vals[np.isfinite(iso_vals)].max()),
                                nunca=int((~np.isfinite(iso_vals)).sum()), n=int(len(iso_vals))),
               base=dict(nivel_ciclo0=nivel0_ref, subida=sub_ref, lamina=lam_ref)),
          open(os.path.join(OUT, 'resumo.json'), 'w'), indent=1, default=lambda o: None if (isinstance(o, float) and not math.isfinite(o)) else float(o))
print('ok', len(df), 'runs', 'custo', len(cst))
