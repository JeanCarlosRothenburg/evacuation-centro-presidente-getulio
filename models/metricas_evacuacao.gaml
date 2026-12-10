/**
 * Name: metricas_evacuacao
 * Experimentos batch baseados na SBA evacuation.gaml com três cenários de estudo distintos
 * Author: Jean Carlos Rothenburg
 * Tags:
 */

model metricas_evacuacao

import "evacuation.gaml"

global {

    string pasta_resultados <- "../results/";

    bool coleta_ativa <- true;

    map<int, point> m_origem <- [];
    map<int, int> m_largada <- [];
    map<int, int> m_saida <- [];
    map<int, int> m_preso <- [];
    map<int, point> m_preso_pos <- [];
    map<int, int> m_preso_via <- [];
    map<int, bool> m_preso_na_via <- [];
    map<int, point> m_destino0 <- [];
    map<int, point> m_destino <- [];
    map<int, float> m_dist <- [];
    map<int, point> m_pos <- [];
    map<int, float> m_rota0 <- [];
    map<int, float> m_livre0 <- [];
    map<int, float> m_lin0 <- [];
    map<int, float> m_tin0 <- [];
    map<int, float> m_livre_real <- [];
    map<int, float> m_perda <- [];
    map<int, float> m_ultimo <- [];
    map<int, int> m_nrec <- [];
    map<int, int> m_parado <- [];
    map<int, int> m_risco <- [];
    map<int, int> m_molhado <- [];
    map<int, float> m_prof <- [];
    map<int, rua> m_via <- [];
    map<rua, int> carga_via <- [];
    map<rua, int> parado_via <- [];
    list<string> serie <- [];

    float custo_coleta_ms <- 0.0;
    float t_init_ms <- 0.0;
    float nivel_ciclo0 <- 0.0;
    bool salvo <- false;
    string tag <- "";

    int n_aguardando <- 0;
    int n_andando <- 0;
    int n_parados <- 0;
    int n_em_risco <- 0;
    int pico_parados <- 0;
    float soma_vel <- 0.0;

    reflex coletar {
        float t0 <- gama.machine_time;

        if (cycle = 0) {
            t_init_ms <- t0 - tempo_inicio;
            nivel_ciclo0 <- nivel_agua;
            tag <- criterio_rota + "_" + quantidade_veiculos + "_" + (coleta_ativa ? "c" : "s") + "_n" + nivel_inicial_agua + "_"
                + (semente > 0 ? string(semente) : "gui" + int(gama.machine_time));
            ask carro {
                int k <- int(self);
                m_origem[k] <- location;
                m_pos[k] <- location;
                m_dist[k] <- 0.0;
                m_rota0[k] <- empty(acum) ? 0.0 : last(acum);
                m_ultimo[k] <- empty(acum) ? 0.0 : last(acum);
                m_nrec[k] <- 0;
                if (saida != nil) {
                    m_destino0[k] <- saida;
                }
                float tl <- 0.0;
                float lin <- 0.0;
                float tin <- 0.0;
                bool fora <- false;
                if (length(acum) > 1 and length(rua_seg) >= length(acum) - 1) {
                    loop i from: 0 to: length(acum) - 2 {
                        float l <- acum[i + 1] - acum[i];
                        float vm <- rua_seg[i].velocidade_maxima;
                        tl <- tl + l / vm;
                        if (!fora) {
                            if (area_centro covers pontos[i + 1]) {
                                lin <- lin + l;
                                tin <- tin + l / vm;
                            } else {
                                float lo <- 0.0;
                                float hi <- 1.0;
                                loop times: 12 {
                                    float mid <- (lo + hi) / 2;
                                    if (area_centro covers (pontos[i] + (pontos[i + 1] - pontos[i]) * mid)) {
                                        lo <- mid;
                                    } else {
                                        hi <- mid;
                                    }
                                }
                                float lp <- l * lo;
                                lin <- lin + lp;
                                tin <- tin + lp / vm;
                                fora <- true;
                            }
                        }
                    }
                }
                m_livre0[k] <- tl;
                m_lin0[k] <- lin;
                m_tin0[k] <- tin;
                m_livre_real[k] <- 0.0;
                m_perda[k] <- 0.0;
                m_parado[k] <- 0;
                m_risco[k] <- 0;
                m_molhado[k] <- 0;
                m_prof[k] <- 0.0;
            }
        }

        map<int, bool> vivo <- carro as_map (int(each) :: true);
        loop k over: m_origem.keys {
            if (!(m_saida contains_key k) and !(vivo contains_key k)) {
                m_saida[k] <- cycle;
            }
        }

        if (coleta_ativa) {
            n_aguardando <- 0;
            n_andando <- 0;
            n_parados <- 0;
            n_em_risco <- 0;
            soma_vel <- 0.0;

            ask carro {
                int k <- int(self);
                m_dist[k] <- m_dist[k] + sqrt((location.x - m_pos[k].x) ^ 2 + (location.y - m_pos[k].y) ^ 2);
                m_pos[k] <- location;

                if (na_via and !(m_largada contains_key k)) {
                    m_largada[k] <- cycle;
                }
                if (preso and !(m_preso contains_key k)) {
                    m_preso[k] <- cycle;
                    m_preso_pos[k] <- location;
                    m_preso_na_via[k] <- na_via;
                    m_preso_via[k] <- (seg < length(rua_seg)) ? int(rua_seg[seg]) : -1;
                }
                if (saida != nil) {
                    m_destino[k] <- saida;
                }
                if (!empty(acum) and last(acum) != m_ultimo[k]) {
                    m_nrec[k] <- m_nrec[k] + 1;
                    m_ultimo[k] <- last(acum);
                }

                if (rota != nil) {
                    if (!na_via) {
                        n_aguardando <- n_aguardando + 1;
                    } else if (speed < 0.01) {
                        n_parados <- n_parados + 1;
                    } else {
                        n_andando <- n_andando + 1;
                    }
                    if (na_via) {
                        soma_vel <- soma_vel + speed;
                        if (velocidade > 0) {
                            m_livre_real[k] <- m_livre_real[k] + step * speed / velocidade;
                            m_perda[k] <- m_perda[k] + step * max(0.0, 1 - speed / velocidade);
                        }
                    }

                    rua v <- nil;
                    if (colisao_ativa) {
                        if (seg < length(rua_seg)) {
                            v <- rua_seg[seg];
                        }
                    } else if (current_edge != nil) {
                        v <- rua(current_edge);
                    }

                    if (v != nil) {
                        if (m_via[k] != v) {
                            carga_via[v] <- (carga_via contains_key v ? carga_via[v] : 0) + 1;
                            m_via[k] <- v;
                        }
                        if (na_via and speed < 0.01) {
                            m_parado[k] <- m_parado[k] + 1;
                            parado_via[v] <- (parado_via contains_key v ? parado_via[v] : 0) + 1;
                        }
                        if (v.estado = "em_risco") {
                            m_risco[k] <- m_risco[k] + 1;
                            n_em_risco <- n_em_risco + 1;
                        }
                        if (v.profundidade > 0) {
                            m_molhado[k] <- m_molhado[k] + 1;
                        }
                        m_prof[k] <- max(m_prof[k], v.profundidade);
                    }
                }
            }

            pico_parados <- max(pico_parados, n_parados);
            int na <- n_andando + n_parados;
            serie << string(cycle) + "," + nivel_agua + "," + vias_alagadas + "," + vias_em_risco + ","
                + length(carro) + "," + total_evacuados + "," + total_presos + ","
                + n_aguardando + "," + n_andando + "," + n_parados + ","
                + (na > 0 ? soma_vel / na : 0.0) + "," + n_em_risco + "," + (gama.machine_time - t0);
        }

        custo_coleta_ms <- custo_coleta_ms + (gama.machine_time - t0);
    }

    int t_fracao (list<int> saidas_ord, float p) {
        int k <- int(ceil(p * quantidade_veiculos));
        return length(saidas_ord) >= k and k > 0 ? saidas_ord[k - 1] : -1;
    }

    reflex salvar when: !salvo and cycle > 0 and ((carro count !(each.sem_caminho or each.preso)) = 0 or cycle >= 3600) {
        salvo <- true;
        string dir <- pasta_resultados;

        string tc <- "id,x0,y0,largada,saida,preso,ciclo_preso,preso_na_via,preso_x,preso_y,preso_via,dest0_x,dest0_y,dest_x,dest_y,"
            + "dist_m,rota0_m,livre0_s,lin0_m,tin0_s,livre_real_s,perda_s,n_rec,parado_ciclos,risco_ciclos,molhado_ciclos,prof_max_m\n";
        loop k over: m_origem.keys {
            point o <- m_origem[k];
            point d0 <- (m_destino0 contains_key k) ? m_destino0[k] : {-1.0, -1.0};
            point d <- (m_destino contains_key k) ? m_destino[k] : {-1.0, -1.0};
            bool pr <- m_preso contains_key k;
            point pp <- pr ? m_preso_pos[k] : {-1.0, -1.0};
            tc <- tc + k + "," + o.x + "," + o.y + ","
                + ((m_largada contains_key k) ? m_largada[k] : -1) + ","
                + ((m_saida contains_key k) ? m_saida[k] : -1) + ","
                + (pr ? 1 : 0) + "," + (pr ? m_preso[k] : -1) + "," + (pr ? (m_preso_na_via[k] ? 1 : 0) : -1) + ","
                + pp.x + "," + pp.y + "," + (pr ? m_preso_via[k] : -1) + ","
                + d0.x + "," + d0.y + "," + d.x + "," + d.y + ","
                + m_dist[k] + "," + m_rota0[k] + "," + m_livre0[k] + "," + m_lin0[k] + "," + m_tin0[k] + ","
                + m_livre_real[k] + "," + m_perda[k] + "," + m_nrec[k] + ","
                + m_parado[k] + "," + m_risco[k] + "," + m_molhado[k] + "," + m_prof[k] + "\n";
        }
        save tc to: dir + "carros_" + tag + ".csv" format: "text" rewrite: true;

        string ts <- "ciclo,nivel,vias_alagadas,vias_em_risco,carros,evacuados,presos,aguardando,andando,parados,vel_media,em_risco,coleta_ms\n";
        loop l over: serie {
            ts <- ts + l + "\n";
        }
        save ts to: dir + "serie_" + tag + ".csv" format: "text" rewrite: true;

        string tr <- "id,x1,y1,x2,y2,comprimento,highway,vmax,cota_minima,estado,ciclo_alagamento,carga,parado_ciclos\n";
        ask rua {
            point p1 <- first(shape.points);
            point p2 <- last(shape.points);
            tr <- tr + int(self) + "," + p1.x + "," + p1.y + "," + p2.x + "," + p2.y + ","
                + shape.perimeter + "," + (highway = nil ? "" : replace(highway, ",", ";")) + "," + velocidade_maxima + "," + cota_minima + ","
                + estado + "," + ciclo_alagamento + ","
                + ((carga_via contains_key self) ? carga_via[self] : 0) + ","
                + ((parado_via contains_key self) ? parado_via[self] : 0) + "\n";
        }
        save tr to: dir + "ruas_" + tag + ".csv" format: "text" rewrite: true;

        string tx <- "x,y\n";
        loop p over: saidas {
            tx <- tx + p.x + "," + p.y + "\n";
        }
        save tx to: dir + "saidas_" + tag + ".csv" format: "text" rewrite: true;

        float t_total_ms <- gama.machine_time - tempo_inicio;

        save "tag,criterio,n,semente,coleta,nivel_inicial,nivel_ciclo0,subida,lamina,lamina_risco,colisao,ciclo_fim,evacuados,presos,sem_caminho,t_init_ms,t_sorteio_ms,t_total_ms,custo_coleta_ms,ciclos\n"
            + tag + "," + criterio_rota + "," + quantidade_veiculos + "," + semente + "," + coleta_ativa + ","
            + nivel_inicial_agua + "," + nivel_ciclo0 + "," + velocidade_subida + "," + lamina_alagamento + "," + lamina_risco + "," + colisao_ativa + ","
            + ciclo_fim + "," + total_evacuados + "," + total_presos + "," + (carro count each.sem_caminho) + ","
            + t_init_ms + ",0," + t_total_ms + "," + custo_coleta_ms + "," + cycle + "\n"
            to: dir + "resumo_" + tag + ".csv" format: "text" rewrite: true;

        list<int> ts_saida <- m_saida.values sort_by each;
        list<int> ev <- m_saida.keys;
        int n_ev <- length(ev);
        int presos_origem <- m_preso.keys count !m_preso_na_via[each];
        float espera <- n_ev = 0 ? 0.0 : mean(ev collect ((m_largada contains_key each ? m_largada[each] : 1) - 1));
        float perda <- n_ev = 0 ? 0.0 : mean(ev collect m_perda[each]);
        float desvio <- n_ev = 0 ? 0.0 : (ev count (m_nrec[each] > 0)) / n_ev;
        string arq <- dir + "execucoes.csv";
        if (coleta_ativa and !file_exists(arq)) {
            save "tag,criterio,n,nivel_inicial,semente,evacuados,presos,presos_na_origem,sem_caminho,T50_s,T90_s,T95_s,T100_s,ciclo_fim,"
                + "t_medio_s,espera_media_s,perda_media_s,frac_desvio,parado_total_ciclos,pico_parados,vias_alagadas_fim,tempo_execucao_s\n"
                to: arq format: "text" rewrite: true;
        }
        if (coleta_ativa) {
            save tag + "," + criterio_rota + "," + quantidade_veiculos + "," + nivel_inicial_agua + "," + semente + ","
                + total_evacuados + "," + total_presos + "," + presos_origem + "," + (carro count each.sem_caminho) + ","
                + t_fracao(ts_saida, 0.5) + "," + t_fracao(ts_saida, 0.9) + "," + t_fracao(ts_saida, 0.95) + ","
                + (empty(ts_saida) ? -1 : last(ts_saida)) + "," + ciclo_fim + ","
                + (n_ev = 0 ? 0.0 : mean(ts_saida)) + "," + espera + "," + perda + "," + desvio + ","
                + sum(m_parado.values) + "," + pico_parados + "," + vias_alagadas + "," + (t_total_ms / 1000) + "\n"
                to: arq format: "text" rewrite: false;
        }

        write "Métricas salvas | " + tag + " | T90: " + t_fracao(ts_saida, 0.9) + " s | evacuados: " + total_evacuados
            + " | presos: " + total_presos + " | " + int(t_total_ms) + " ms";
    }
}

experiment base_200 type: batch repeat: 1 parallel: false keep_simulations: false until: salvo or cycle >= 3700 {
    parameter "Critério" var: criterio_rotulo among: ["Distância", "Tempo"];
    parameter "Quantidade" var: quantidade_veiculos among: [200];
    parameter "Nível inicial" var: nivel_inicial_agua among: [0.0];
    parameter "Semente" var: semente among: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30];
    method exploration;
}

experiment demanda_400 type: batch repeat: 1 parallel: false keep_simulations: false until: salvo or cycle >= 3700 {
    parameter "Critério" var: criterio_rotulo among: ["Distância", "Tempo"];
    parameter "Quantidade" var: quantidade_veiculos among: [400];
    parameter "Nível inicial" var: nivel_inicial_agua among: [0.0];
    parameter "Semente" var: semente among: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30];
    method exploration;
}

experiment aviso_tardio type: batch repeat: 1 parallel: false keep_simulations: false until: salvo or cycle >= 3700 {
    parameter "Critério" var: criterio_rotulo among: ["Distância"];
    parameter "Quantidade" var: quantidade_veiculos among: [200];
    parameter "Nível inicial" var: nivel_inicial_agua among: [1.0, 2.0, 3.0];
    parameter "Semente" var: semente among: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30];
    method exploration;
}
