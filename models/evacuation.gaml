/**
 * Name: evacuation
 * SBA de evacuação veicular em cenários de inundação
 * no bairro Centro do município de Presidente Getúlio.
 * Author: Jean Carlos Rothenburg
 */

model evacuation

global {

    field<float> terrain <- field(
        file("../includes/dem/mdt2_5_bairro_centro_buffer_500m.tif")
    );

    file limites_bairro_centro <- shape_file(
        "../includes/limits/limites_bairro_centro.shp",
        "EPSG:31982",
        true
    );

    file cursos_dagua <- shape_file(
        "../includes/hydro/cursos_dagua_bairro_centro_z.shp",
        "EPSG:31982",
        true
    );

    file limite_agua_file <- shape_file(
        "../includes/hydro/limites_agua_centro.shp",
        "EPSG:31982"
    );

    file rede_viaria_edges <- shape_file(
        "../includes/roads/rede_viaria_bairro_centro_edges.shp",
        "EPSG:31982",
        true
    );

    file rede_viaria_nodes <- shape_file(
        "../includes/roads/rede_viaria_bairro_centro_nodes.shp",
        "EPSG:31982",
        true
    );

    geometry shape <- envelope(
        shape_file(
            "../includes/limits/limites_bairro_centro_buffer_500m.shp",
            "EPSG:31982"
        )
    );

    geometry limite_agua <- nil;

    float z_base <- 246.9275;

    float nivel_inicial_agua <- 0.0;

    float nivel_agua <- 0.0;

    float velocidade_subida <- 0.05;

    float lamina_alagamento <- 0.30;

    float lamina_risco <- 0.0;

    int vias_alagadas <- 0;

    int vias_em_risco <- 0;

    float elevacao_minima_centro <- 0.0;

    graph rede_viaria;

    geometry area_centro;

    string criterio_rotulo <- "Distância";
    string criterio_rota;
    map<string, string> criterios <- ["Distância"::"distancia", "Tempo"::"tempo"];

    int quantidade_veiculos <- 1;

    float elevacao_visual <- 3.0;

    string caminho_carro <- "../includes/car/car.obj";

    obj_file modelo_carro <- file_exists(caminho_carro) ? obj_file(caminho_carro) : nil;

    bool carro_3d <- false;

    bool debug <- false;

    bool colisao <- true;
    bool colisao_ativa <- false;
    float comprimento_carro <- 4.5;
    float folga_minima <- 2.0;

    map<point, bool> cruzamentos <- [];

    map<point, carro> reserva_no <- [];

    list<point> saidas <- [];

    map<rua, float> custo_rua;

    float custo_total_rede <- 0.0;

    map<rua, float> pesos_movimento;

    map<point, point> saida_por_origem <- [];

    int total_evacuados <- 0;

    int total_presos <- 0;

    int ciclo_fim <- -1;

    float tempo_inicio;

    int semente <- 0;

    init {

        if (semente > 0) {
            seed <- float(semente);
        }

        tempo_inicio <- gama.machine_time;

        create bairro from: limites_bairro_centro;

        area_centro <- polygon(first(bairro).shape.points);

        create curso_dagua from: cursos_dagua;

        create rua from: rede_viaria_edges with: [
            highway::read("highway"),
            maxspeed::read("maxspeed")
        ];

        ask rua {
            velocidade_maxima <- obter_velocidade_maxima();
        }

        pesos_movimento <- rua as_map (each :: each.shape.perimeter);

        create no_rede from: rede_viaria_nodes;

        list<no_rede> nos_centro <- no_rede where (area_centro covers each.location);
        write "Nós dentro do Centro: " + length(nos_centro) + " de " + length(no_rede);

        if (empty(nos_centro)) {
            error "Nenhum nó da rede dentro do Centro";
        }

        loop r over: rua {
            point p1 <- first(r.shape.points);
            point p2 <- last(r.shape.points);
            bool dentro1 <- area_centro covers p1;
            bool dentro2 <- area_centro covers p2;

            if (dentro1 and !dentro2) {
                saidas <+ p2;
            }

            if (dentro2 and !dentro1) {
                saidas <+ p1;
            }
        }
        saidas <- remove_duplicates(saidas);
        write "Saídas do Centro: " + length(saidas);

        if (empty(saidas)) {
            error "Nenhuma saída do Centro na rede";
        }

        do atualizar_pesos;

        loop v over: rede_viaria.vertices {
            if (length(remove_duplicates((rede_viaria predecessors_of v) + (rede_viaria successors_of v))) >= 3) {
                cruzamentos[point(v)] <- true;
            }
        }
        write "Cruzamentos: " + length(cruzamentos);

        colisao_ativa <- colisao;

        float tempo_rotas <- gama.machine_time;
        create carro number: quantidade_veiculos {
            location <- one_of(nos_centro).location;
            do calcular_rota;
        }
        write "Carros criados: " + length(carro) + " | sem caminho: " + length(carro where each.sem_caminho);
        write "Tempo de cálculo das rotas: " + (gama.machine_time - tempo_rotas) + " ms";

        loop g over: limite_agua_file {
            limite_agua <- g;
        }

        elevacao_minima_centro <- min(
            (terrain values_in polygon(first(bairro).shape.points collect {each.x, each.y}))
                where (each > 0)
        );

        nivel_agua <- z_base + nivel_inicial_agua;
        write "Elevação mínima do Centro: " + (elevacao_minima_centro with_precision 4)
            + " m | z_base: " + z_base + " m | nível inicial: "
            + (nivel_agua with_precision 2) + " m";

        limite_agua <- limite_agua set_z(
            limite_agua.points collect nivel_agua
        );

        do atualizar_vias_alagadas;
        write "Cota mínima das vias: de " + (min(rua collect each.cota_minima) with_precision 2)
            + " a " + (max(rua collect each.cota_minima) with_precision 2) + " m";

        write "nós: " + length(no_rede) + " | ruas: " + length(rua) + " | bairros: " + length(bairro);

        write "Inicialização: " + (gama.machine_time - tempo_inicio) + " ms";

    }

    action atualizar_pesos {

        criterio_rota <- criterios[criterio_rotulo];
        write "Critério de rota: " + criterio_rotulo;

        custo_rua <- rua as_map (each :: (criterio_rota = "tempo"
            ? each.shape.perimeter / each.velocidade_maxima
            : each.shape.perimeter));

        custo_total_rede <- sum(custo_rua.values);

        rede_viaria <- (directed(as_edge_graph(rua)) with_shortest_path_algorithm "Dijkstra") with_weights pesos_rota();

        saida_por_origem <- [];

    }

    map<rua, float> pesos_rota {
        return rua as_map (each :: (each.estado = "alagada"
            ? custo_rua[each] + custo_total_rede
            : custo_rua[each]));
    }

    reflex trocar_criterio when: criterios[criterio_rotulo] != criterio_rota {

        do atualizar_pesos;

        ask carro {
            do calcular_rota;
        }

    }

    reflex fim_evacuacao when: ciclo_fim < 0 and empty(carro where !(each.sem_caminho or each.preso)) {

        ciclo_fim <- cycle;
        write "Fim da evacuação | ciclo " + cycle + " | evacuados: " + total_evacuados
            + " | presos: " + total_presos + " | sem caminho: " + length(carro where each.sem_caminho)
            + " | tempo: " + (gama.machine_time - tempo_inicio) + " ms";

    }

    reflex inundacao {

        nivel_agua <- nivel_agua + velocidade_subida;

        limite_agua <- limite_agua set_z(
            limite_agua.points collect nivel_agua
        );

        do atualizar_vias_alagadas;

    }

    action atualizar_vias_alagadas {

        list<rua> novas_alagadas <- [];

        ask rua {
            profundidade <- max(0.0, nivel_agua - cota_minima);

            if (estado != "alagada") {
                if (nivel_agua >= cota_minima + lamina_alagamento) {
                    estado <- "alagada";
                    ciclo_alagamento <- cycle;
                    novas_alagadas << self;
                } else if (nivel_agua >= cota_minima + lamina_risco) {
                    estado <- "em_risco";
                }
            }
        }

        vias_alagadas <- rua count (each.estado = "alagada");
        vias_em_risco <- rua count (each.estado = "em_risco");

        if (!empty(novas_alagadas)) {
            float t0 <- gama.machine_time;

            rede_viaria <- rede_viaria with_weights (novas_alagadas as_map (each :: custo_rua[each] + custo_total_rede));
            saida_por_origem <- [];

            list<carro> afetados <- carro where (each.rota != nil and each.rota_passa_por(novas_alagadas));
            ask afetados {
                do calcular_rota;
            }

            write "Ciclo " + cycle + " | nível " + (nivel_agua with_precision 2) + " m | vias alagadas: "
                + vias_alagadas + " de " + length(rua) + " | em risco: " + vias_em_risco
                + " | rotas recalculadas: " + length(afetados) + " | presos: " + total_presos
                + " | " + (gama.machine_time - t0) + " ms";
        }

    }

}


species bairro {

    aspect default {

        draw shape
            color: #red
            width: 10;

    }

}


species curso_dagua {

    aspect default {

        draw shape translated_by {0, 0, elevacao_visual}
            color: #blue
            width: 5;

    }

}


species rua {

    string highway;
    string maxspeed;

    float cota_minima;

    string estado <- "livre";

    int ciclo_alagamento <- -1;

    float profundidade <- 0.0;

    geometry shape_3d <- linha_sobre_relevo();

    geometry linha_sobre_relevo {

        list<point> amostras <- [];

        loop i from: 0 to: length(shape.points) - 2 {
            point a <- shape.points[i];
            point b <- shape.points[i + 1];
            int partes <- max(1, int(ceil((a distance_to b) / 10.0)));

            loop k from: 0 to: partes - 1 {
                amostras << a + (b - a) * (k / partes);
            }
        }

        amostras << last(shape.points);

        cota_minima <- #max_float;
        list<point> pontos <- [];

        loop p over: amostras {
            float cota <- terrain[p];

            if (cota > 0) {
                cota_minima <- min(cota_minima, cota);
            }

            pontos << {p.x, p.y, cota + elevacao_visual};
        }

        return polyline(pontos);
    }

    float velocidade_maxima <- 30.0 / 3.6;

    float obter_velocidade_maxima {

        if (maxspeed != nil and maxspeed != "" and float(maxspeed) > 0) {

            return float(maxspeed) / 3.6;

        }

        if (highway = "motorway") {
            return 80.0 / 3.6;
        }

        if (highway = "trunk") {
            return 80.0 / 3.6;
        }

        if (highway = "primary") {
            return 60.0 / 3.6;
        }

        if (highway = "secondary") {
            return 60.0 / 3.6;
        }

        if (highway = "tertiary") {
            return 40.0 / 3.6;
        }

        if (highway = "residential") {
            return 30.0 / 3.6;
        }

        if (highway = "unclassified") {
            return 30.0 / 3.6;
        }

        if (highway = "service") {
            return 30.0 / 3.6;
        }

        return 30.0 / 3.6;
    }

    aspect default {

        draw shape_3d
            color: (estado = "alagada" ? #red : (estado = "em_risco" ? #yellow : #gray))
            width: 2;

    }

}


species no_rede {

    point posicao_3d <- {
        location.x,
        location.y,
        terrain[location] + elevacao_visual
    };

    aspect default {

        draw sphere(3)
            color: #green
            at: posicao_3d;

    }

}


species carro skills: [moving] {

    path rota <- nil;

    point saida <- nil;

    bool sem_caminho <- false;

    bool preso <- false;

    float velocidade <- 30.0 / 3.6;

    obj_file modelo <- modelo_carro;

    list<point> pontos <- [];
    list<float> acum <- [];
    list<rua> rua_seg <- [];
    float s <- 0.0;
    int seg <- 0;
    point dir <- nil;

    list<int> nos_rota <- [];

    map<point, float> nos_reservados <- [];

    bool na_via <- false;

    int ciclos_parado <- 0;

    action calcular_rota {

        point origem <- location;
        list<point> trecho <- [location];
        list<rua> ruas_trecho <- [];

        if (colisao_ativa and na_via and length(pontos) > seg + 1) {
            int j <- seg + 1;
            loop while: j < length(pontos) - 1 and rua_seg[j] = rua_seg[seg] {
                j <- j + 1;
            }
            loop k from: seg + 1 to: j {
                if (dist2d(last(trecho), pontos[k]) > 0.001) {
                    trecho << pontos[k];
                    ruas_trecho << rua_seg[seg];
                }
            }
            origem <- pontos[j];
        }

        if (!(colisao_ativa and na_via and (saidas contains origem) and !(ruas_trecho one_matches (each.estado = "alagada")))) {

            rota <- nil;
            saida <- nil;

            if (saida_por_origem contains_key origem) {
                if (saida_por_origem[origem] != nil) {
                    rota <- path_between(rede_viaria, origem, saida_por_origem[origem]);
                }
            } else {
                float melhor_custo <- #max_float;

                loop s_ over: saidas {
                    path p <- path_between(rede_viaria, origem, s_);

                    if (p != nil and !empty(p.edges) and p.weight < melhor_custo) {
                        rota <- p;
                        melhor_custo <- p.weight;
                    }
                }

                saida_por_origem[origem] <- (rota = nil ? nil : rota.target);
            }

            if ((ruas_trecho one_matches (each.estado = "alagada"))
                or (rota != nil and (rota.edges one_matches (rua(each).estado = "alagada")))) {
                rota <- nil;
                saida <- nil;
                if (!preso) {
                    total_presos <- total_presos + 1;
                    write string(self) + " preso no ciclo " + cycle;
                }
                preso <- true;
            } else if (rota = nil) {
                if (!sem_caminho) {
                    write string(self) + " sem caminho até uma saída";
                }
                sem_caminho <- true;
            } else {
                sem_caminho <- false;
                saida <- rota.target;
                velocidade <- rua(first(rota.edges)).velocidade_maxima;
            }

            if (rota = nil) {
                do liberar_nos(true);
            } else {
                do preparar_trecho(trecho, ruas_trecho);
            }
        }

    }

    action preparar_trecho (list<point> trecho, list<rua> ruas_trecho) {

        map<point, float> relativos <- nos_reservados.keys as_map (each :: nos_reservados[each] - s);

        list<geometry> arestas <- rota.edges;
        int n <- length(arestas);
        list<list<point>> orientadas <- list_with(n, []);
        point fim <- rota.target;

        loop i from: 0 to: n - 1 {
            int k <- n - 1 - i;
            list<point> pts <- arestas[k].points;
            if (dist2d(first(pts), fim) < dist2d(last(pts), fim)) {
                pts <- reverse(pts);
            }
            orientadas[k] <- pts;
            fim <- first(pts);
        }

        pontos <- copy(trecho);
        rua_seg <- copy(ruas_trecho);

        loop k from: 0 to: n - 1 {
            list<point> pts <- orientadas[k];
            int j0 <- 1;

            if (k = 0 and length(trecho) = 1) {
                float melhor <- #max_float;
                loop j from: 0 to: length(pts) - 2 {
                    float e <- dist_segmento(location, pts[j], pts[j + 1]);
                    if (e < melhor) {
                        melhor <- e;
                        j0 <- j + 1;
                    }
                }
            }

            loop j from: j0 to: length(pts) - 1 {
                if (dist2d(last(pontos), pts[j]) > 0.001) {
                    pontos << pts[j];
                    rua_seg << rua(arestas[k]);
                }
            }
        }

        acum <- [0.0];
        loop i from: 1 to: length(pontos) - 1 {
            acum << acum[i - 1] + dist2d(pontos[i - 1], pontos[i]);
        }

        s <- 0.0;
        seg <- 0;
        dir <- direcao(0);

        nos_rota <- [];
        loop i from: 0 to: length(pontos) - 1 {
            if ((i = 0 and !na_via) or (cruzamentos contains_key pontos[i])) {
                nos_rota << i;
            }
        }

        loop no over: relativos.keys {
            int idx <- pontos index_of no;
            if (relativos[no] < 0) {
                nos_reservados[no] <- relativos[no];
            } else if (idx >= 0) {
                nos_reservados[no] <- acum[idx];
            } else {
                if (reserva_no[no] = self) {
                    remove key: no from: reserva_no;
                }
                remove key: no from: nos_reservados;
            }
        }

    }

    float dist2d (point a, point b) {
        return sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2);
    }

    float dist_segmento (point p, point a, point b) {
        float l <- dist2d(a, b);
        if (l < 0.001) {
            return dist2d(p, a);
        }
        float t <- max(0.0, min(l, ((p.x - a.x) * (b.x - a.x) + (p.y - a.y) * (b.y - a.y)) / l));
        return sqrt((a.x + (b.x - a.x) * t / l - p.x) ^ 2 + (a.y + (b.y - a.y) * t / l - p.y) ^ 2);
    }

    point direcao (int i) {
        float l <- acum[i + 1] - acum[i];
        return {(pontos[i + 1].x - pontos[i].x) / l, (pontos[i + 1].y - pontos[i].y) / l};
    }

    bool rota_passa_por (list<rua> ruas) {

        if (colisao_ativa) {
            loop k from: seg to: length(rua_seg) - 1 {
                if (rua_seg[k] in ruas) {
                    return true;
                }
            }
            return false;
        }

        list<geometry> arestas <- rota.edges;
        int inicio <- current_edge = nil ? 0 : max(0, arestas index_of current_edge);

        loop k from: inicio to: length(arestas) - 1 {
            if (rua(arestas[k]) in ruas) {
                return true;
            }
        }

        return false;
    }

    float posicao_na_rota (carro c, float s_max) {
        point p <- c.location;

        loop i from: seg to: length(pontos) - 2 {
            if (acum[i] > s_max) {
                break;
            }

            point a <- pontos[i];
            float l <- acum[i + 1] - acum[i];
            float ux <- (pontos[i + 1].x - a.x) / l;
            float uy <- (pontos[i + 1].y - a.y) / l;
            float t <- max(0.0, min(l, (p.x - a.x) * ux + (p.y - a.y) * uy));

            if (sqrt((a.x + ux * t - p.x) ^ 2 + (a.y + uy * t - p.y) ^ 2) < 0.5
                and (c.dir = nil or c.dir.x * ux + c.dir.y * uy > 0.5)) {
                float sc <- acum[i] + t;

                if (sc > s + 0.001 or (abs(sc - s) <= 0.001 and int(c) < int(self))) {
                    return sc;
                }
            }
        }

        return -1.0;
    }

    float avanco_permitido {

        float d <- velocidade * step;
        float raio <- d + 5 * (comprimento_carro + folga_minima);

        float lider <- #max_float;
        loop c over: carro at_distance raio {
            if (c != self and c.na_via) {
                float sc <- posicao_na_rota(c, s + raio);
                if (sc >= 0 and sc < lider) {
                    lider <- sc;
                }
            }
        }

        d <- min(d, lider - comprimento_carro - folga_minima - s);

        float zona <- comprimento_carro + folga_minima;
        float cadeia_max <- 2 * comprimento_carro + folga_minima;
        int k <- 0;

        loop while: k < length(nos_rota) {
            int i <- nos_rota[k];
            float sn <- acum[i];

            if (sn - zona > s + d) {
                break;
            }

            if (sn >= s - 0.001 and !(nos_reservados contains_key pontos[i])) {
                list<int> cadeia <- [i];
                int j <- k + 1;
                loop while: j < length(nos_rota) and acum[nos_rota[j]] - acum[last(cadeia)] <= cadeia_max {
                    cadeia << nos_rota[j];
                    j <- j + 1;
                }

                bool livre <- cadeia all_match (!(reserva_no contains_key pontos[each]) or reserva_no[pontos[each]] = self);
                bool espaco <- lider >= acum[last(cadeia)] + cadeia_max;

                if (livre and espaco) {
                    loop x over: cadeia {
                        reserva_no[pontos[x]] <- self;
                        nos_reservados[pontos[x]] <- acum[x];
                    }
                    k <- j;
                } else {
                    d <- min(d, sn - zona - s);
                    break;
                }
            } else {
                k <- k + 1;
            }
        }

        return max(0.0, d);
    }

    action avancar (float d) {
        int n <- length(pontos);
        s <- min(s + d, last(acum));

        loop while: seg < n - 2 and acum[seg + 1] <= s {
            seg <- seg + 1;
        }

        if (s >= last(acum)) {
            location <- last(pontos);
        } else {
            location <- pontos[seg] + (pontos[seg + 1] - pontos[seg]) * ((s - acum[seg]) / (acum[seg + 1] - acum[seg]));
        }

        dir <- direcao(seg);
        heading <- pontos[seg] towards pontos[seg + 1];
        speed <- d / step;
    }

    action liberar_nos (bool todos) {
        loop no over: copy(nos_reservados.keys) {
            if (todos or s >= nos_reservados[no] + comprimento_carro) {
                if (reserva_no[no] = self) {
                    remove key: no from: reserva_no;
                }
                remove key: no from: nos_reservados;
            }
        }
    }

    reflex mover when: rota != nil {

        rua via_atual <- colisao_ativa ? rua_seg[seg] : (current_edge = nil ? nil : rua(current_edge));

        if (via_atual != nil) {
            velocidade <- via_atual.velocidade_maxima;

            if (debug) {
                write "Via: " + via_atual;
                write "Highway: " + via_atual.highway;
                write "Maxspeed: " + via_atual.maxspeed;
                write "Velocidade usada: " + velocidade + " m/s";
                write "Velocidade usada: " + velocidade * 3.6 + " km/h";
            }
        }

        if (!colisao_ativa) {
            do follow path: rota speed: velocidade move_weights: pesos_movimento;
        } else {
            float d <- avanco_permitido();

            if (d > 0.001) {
                na_via <- true;
                do avancar(d);
                ciclos_parado <- 0;
            } else {
                speed <- 0.0;
                ciclos_parado <- ciclos_parado + 1;
            }

            do liberar_nos(false);
        }

        if (debug) {
            write "Speed do carro: " + speed + " m/s";
            write "Speed do carro: " + speed * 3.6 + " km/h";
            write "Real speed: " + real_speed + " m/s";
            write "Real speed: " + real_speed * 3.6 + " km/h";
            write "-----------------------------";
        }
    }

    reflex verificar_saida when: rota != nil {

        if (!(area_centro covers location) or location = saida) {

            if (debug) {
                write "CARRO EVACUOU O CENTRO: " + self;
            }

            total_evacuados <- total_evacuados + 1;

            do liberar_nos(true);
            do die;
        }
    }

    aspect default {

        float tamanho <- 50.0;

        if (carro_3d and modelo != nil) {
            draw modelo
                size: tamanho
                at: {location.x, location.y, terrain[location] + elevacao_visual + 0.74 * tamanho / 4.5}
                rotate: heading;
        } else {
            draw box(tamanho, tamanho * 1.8 / 4.5, tamanho * 1.5 / 4.5)
                at: {location.x, location.y, terrain[location] + elevacao_visual}
                rotate: heading
                color: (preso ? #red : #orange);
        }

    }

}


experiment main type: gui {

    parameter "Critério da rota de evacuação"
        var: criterio_rotulo
        among: ["Distância", "Tempo"]
        category: "Veículos";

    parameter "Quantidade"
        var: quantidade_veiculos
        min: 1
        category: "Veículos";

    parameter "Carro 3D (obj)"
        var: carro_3d
        category: "Veículos";

    parameter "Colisão entre carros"
        var: colisao
        category: "Veículos";

    parameter "Nível inicial da água (m)"
        var: nivel_inicial_agua
        category: "Inundação";

    parameter "Elevação por ciclo (m)"
        var: velocidade_subida
        min: 0.0
        category: "Inundação";

    parameter "Semente (0 = aleatória)"
        var: semente
        min: 0
        category: "Simulação";

    output {

        monitor "Carros no Centro"
            value: length(carro);

        monitor "Carros evacuados"
            value: total_evacuados;

        monitor "Carros presos"
            value: total_presos;

        monitor "Aguardando largada"
            value: carro count (!each.na_via and each.rota != nil);

        monitor "Parados há mais de 60 ciclos"
            value: carro count (each.rota != nil and each.ciclos_parado > 60);

        monitor "Arestas da rede"
            value: length(rede_viaria.edges);

        monitor "Nós da rede"
            value: length(rede_viaria.vertices);

        monitor "Nível da água"
            value: nivel_agua
            with_precision 2;

        monitor "Vias alagadas"
            value: vias_alagadas;

        monitor "Vias em risco"
            value: vias_em_risco;

        monitor "Elevação mínima do Centro"
            value: elevacao_minima_centro
            with_precision 2;

        monitor "Z da água"
            value: first(limite_agua.points).z
            with_precision 2;

        display graficos type: 2d refresh: every(1 #cycle) {
            chart "Evacuação" type: series x_label: "Ciclo (s)" {
                data "Evacuados" value: total_evacuados color: #green marker: false;
                data "Presos" value: total_presos color: #red marker: false;
                data "No Centro" value: length(carro) color: #orange marker: false;
                data "Parados" value: carro count (each.rota != nil and each.na_via and each.speed < 0.01) color: #gray marker: false;
            }
        }

        display mapa type: opengl {

            mesh terrain
                scale: 1.0
                grayscale: true
                triangulation: true
                smooth: true
                refresh: false;

            graphics agua {

                draw limite_agua
                    color: #blue
                    lighted: false
                    border: false;

            }

            species bairro
                refresh: false
                position: {0,0,0.001};

            species curso_dagua
                refresh: false;

            species rua
                refresh: true;

            species no_rede
                refresh: false;

            species carro
                refresh: true;

        }

    }

}
