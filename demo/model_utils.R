find_input_file <- function(root_dir, exact_name, pattern) {
  direct <- file.path(root_dir, exact_name)
  if (file.exists(direct)) {
    return(direct)
  }
  candidates <- list.files(root_dir, pattern = pattern, full.names = TRUE)
  if (length(candidates) > 0) {
    return(candidates[[1]])
  }
  NA_character_
}

expand_shift_counts <- function(counts, labels, n_people) {
  vec <- rep(labels, pmax(0, as.integer(round(counts))))
  if (length(vec) < n_people) {
    vec <- c(vec, rep("Sin turno", n_people - length(vec)))
  }
  vec[seq_len(n_people)]
}

build_shift_detail <- function(actual_shifts, proposed_shifts) {
  n_people <- max(length(actual_shifts), length(proposed_shifts))
  data.frame(
    asesor = paste("Asesor", seq_len(n_people)),
    plan_actual = c(actual_shifts, rep("Sin turno", n_people - length(actual_shifts))),
    reorganizado = c(proposed_shifts, rep("Sin turno", n_people - length(proposed_shifts))),
    cambio = ifelse(
      c(actual_shifts, rep("Sin turno", n_people - length(actual_shifts))) ==
        c(proposed_shifts, rep("Sin turno", n_people - length(proposed_shifts))),
      "Sin cambio",
      "Cambia"
    ),
    stringsAsFactors = FALSE
  )
}

load_turnos_demo_data <- function(root_dir) {
  if (!requireNamespace("readxl", quietly = TRUE) ||
      !requireNamespace("dplyr", quietly = TRUE) ||
      !requireNamespace("tidyr", quietly = TRUE) ||
      !requireNamespace("lpSolve", quietly = TRUE)) {
    return(list(
      ok = FALSE,
      reason = "Faltan paquetes R requeridos (readxl, dplyr, tidyr, lpSolve)."
    ))
  }

  `%>%` <- dplyr::`%>%`
  EXCLUIDAS <- c("TB PCSI", "TB MGCHM")

  ruta_base <- find_input_file(root_dir, "BD The Box Presentacion 30.08.xlsx", "^BD The Box Presentacion.*\\.xlsx$")
  ruta_hor <- find_input_file(root_dir, "Horarios_y_Headcount_S34-S38.xlsx", "^Horarios.*\\.xlsx$")

  if (!file.exists(ruta_base) || !file.exists(ruta_hor)) {
    return(list(
      ok = FALSE,
      reason = "No se encontró la base horaria o el archivo de horarios/headcount."
    ))
  }

  raw <- readxl::read_excel(ruta_base, sheet = "BD Venta por hora")
  raw <- raw[, 1:13]
  names(raw) <- c(
    "anio", "semana", "fecha", "inicio_semana", "hora", "categoria",
    "nro_tienda", "tienda", "nombre_tienda", "flujo", "transacciones",
    "venta", "unidades"
  )
  raw <- raw %>%
    dplyr::mutate(
      dplyr::across(c(anio, semana, hora, flujo, transacciones, venta, unidades), as.numeric),
      fecha = as.Date(fecha),
      dplyr::across(c(categoria, tienda), as.character)
    )

  dep <- raw %>%
    dplyr::filter(categoria == "THE BOX", hora >= 10, hora <= 21, flujo >= transacciones, flujo > 0)
  d14 <- dep %>%
    dplyr::filter(anio == 2026, semana >= 2, semana <= 34, !tienda %in% EXCLUIDAS)

  ph <- readxl::read_excel(ruta_hor, sheet = "Por hora")
  hcols <- grep("^[0-9]{2}:00$", names(ph), value = TRUE)
  ph <- ph[, c(names(ph)[c(1, 3, 4)], hcols)]
  names(ph)[1:3] <- c("tienda", "semana", "dia")
  ph <- ph %>%
    tidyr::pivot_longer(dplyr::all_of(hcols), names_to = "h", values_to = "staff") %>%
    dplyr::mutate(
      hora = as.numeric(substr(h, 1, 2)),
      staff = as.numeric(staff),
      dow = match(dia, c("L", "M", "X", "J", "V", "S", "D"))
    ) %>%
    dplyr::filter(grepl("^TB", tienda), !tienda %in% EXCLUIDAS, hora >= 10, hora <= 21)

  d14d <- d14 %>% dplyr::mutate(dow = as.integer(format(fecha, "%u")))
  nd <- d14d %>%
    dplyr::group_by(tienda, dow) %>%
    dplyr::summarise(nd = dplyr::n_distinct(fecha), .groups = "drop")
  fe <- d14d %>%
    dplyr::group_by(tienda, dow, hora) %>%
    dplyr::summarise(f = sum(flujo), .groups = "drop") %>%
    dplyr::left_join(nd, by = c("tienda", "dow")) %>%
    dplyr::mutate(fe = f / nd)

  X <- ph %>%
    dplyr::left_join(fe %>% dplyr::select(tienda, dow, hora, fe), by = c("tienda", "dow", "hora"))
  base38 <- X %>%
    dplyr::filter(semana == 38) %>%
    dplyr::select(tienda, dow, hora, staff, fe)

  hc <- readxl::read_excel(ruta_hor, sheet = "S38") %>%
    dplyr::select(tienda = 1, L, M, X, J, V, S, D) %>%
    tidyr::pivot_longer(-tienda, names_to = "dia", values_to = "personas") %>%
    dplyr::mutate(dow = match(dia, c("L", "M", "X", "J", "V", "S", "D")))

  horas <- 10:21
  cat_turnos <- c(
    "10:00-14:00", "10:00-17:00", "10:00-18:00", "10:00-19:00", "10:00-20:00",
    "10:00-21:00", "10:00-22:00", "11:00-20:00", "11:00-21:00", "11:00-22:00",
    "12:00-21:00", "12:00-22:00", "13:00-21:00", "13:00-22:00", "14:00-21:00",
    "14:00-22:00", "15:00-21:00", "15:00-22:00", "16:00-22:00", "18:00-22:00"
  )

  ini <- as.numeric(substr(cat_turnos, 1, 2))
  fin <- as.numeric(substr(cat_turnos, 7, 8))
  A <- sapply(seq_along(cat_turnos), function(k) as.numeric(horas >= ini[k] & horas < fin[k]))
  largo <- colSums(A)
  e_p <- as.numeric(horas >= 18)

  solve_day <- function(d, personas, r) {
    d <- d[match(horas, d$hora), ]
    req <- pmax(0, d$fe / 9 - r * e_p)
    req7 <- pmax(0, d$fe / 7 - r * e_p)
    K <- length(cat_turnos)
    H <- length(horas)
    M <- rbind(
      cbind(A, diag(H), matrix(0, H, H)),
      cbind(A, matrix(0, H, H), diag(H)),
      cbind(A, matrix(0, H, 2 * H)),
      c(largo, rep(0, 2 * H)),
      c(rep(1, K), rep(0, 2 * H))
    )
    sol <- lpSolve::lp(
      "min",
      c(rep(0, K), rep(1, H), rep(0.1, H)),
      M,
      c(rep(">=", 3 * H), "<=", "<="),
      c(req, req7, pmin(2, d$staff), sum(d$staff), personas),
      int.vec = seq_len(K)
    )
    list(
      status = sol$status,
      x = round(sol$solution[seq_len(K)]),
      cobertura = as.vector(A %*% round(sol$solution[seq_len(K)])) + r * e_p,
      objetivo = sol$objval
    )
  }

  reconstruct_current <- function(actual_staff, personas) {
    K <- ncol(A)
    H <- length(horas)
    M <- rbind(
      cbind(A, diag(H), -diag(H)),
      c(rep(1, K), rep(0, 2 * H)),
      c(largo, rep(0, 2 * H))
    )
    sol <- lpSolve::lp(
      "min",
      c(rep(0, K), rep(1, H), rep(1, H)),
      M,
      c(rep("=", H), "=", "="),
      c(actual_staff, personas, sum(actual_staff)),
      int.vec = seq_len(K)
    )
    if (sol$status != 0) {
      return(rep("No reconstruido", personas))
    }
    x <- round(sol$solution[seq_len(K)])
    expand_shift_counts(x, cat_turnos, personas)
  }

  reparto_refuerzos <- function(tda, R, rmax = 6) {
    dias <- lapply(1:7, function(dd) base38 %>% dplyr::filter(tienda == tda, dow == dd))
    pers <- sapply(1:7, function(dd) hc$personas[hc$tienda == tda & hc$dow == dd])
    V <- sapply(1:7, function(dd) sapply(0:rmax, function(r) solve_day(dias[[dd]], pers[dd], r)$objetivo))
    f <- matrix(Inf, 8, R + 1)
    arg <- matrix(NA_integer_, 8, R + 1)
    f[1, 1] <- 0
    for (k in 1:7) {
      for (q in 0:R) {
        for (r in 0:min(rmax, q)) {
          val <- f[k, q - r + 1] + V[r + 1, k]
          if (val < f[k + 1, q + 1]) {
            f[k + 1, q + 1] <- val
            arg[k + 1, q + 1] <- r
          }
        }
      }
    }
    q <- which.min(f[8, ]) - 1
    rs <- integer(7)
    for (k in 7:1) {
      rs[k] <- arg[k + 1, q + 1]
      q <- q - rs[k]
    }
    rs
  }

  rs_j <- reparto_refuerzos("TB JPSU", 21)

  build_day <- function(day_index, refuerzo_mostrar) {
    d <- base38 %>% dplyr::filter(tienda == "TB JPSU", dow == day_index)
    d <- d[match(horas, d$hora), ]
    personas <- hc$personas[hc$tienda == "TB JPSU" & hc$dow == day_index]

    sol_same <- solve_day(d, personas, 0)
    sol_ref <- solve_day(d, personas, refuerzo_mostrar)

    hourly <- data.frame(
      hora = horas,
      flujo = d$fe,
      actual = d$staff,
      propuesta = sol_same$cobertura,
      refuerzo = sol_ref$cobertura
    )

    punta <- hourly$hora >= 18
    actual_shifts <- reconstruct_current(hourly$actual, personas)
    propuesta_shifts <- expand_shift_counts(sol_same$x, cat_turnos, personas)

    list(
      personas = personas,
      refuerzo = refuerzo_mostrar,
      hourly = hourly,
      shift_counts_same = stats::setNames(sol_same$x, cat_turnos),
      shift_counts_ref = stats::setNames(sol_ref$x, cat_turnos),
      shift_detail = build_shift_detail(actual_shifts, propuesta_shifts),
      metrics = list(
        horas_actual = sum(hourly$actual),
        horas_propuesta = sum(hourly$propuesta),
        carga_actual_punta = sum(hourly$flujo[punta]) / sum(hourly$actual[punta]),
        carga_propuesta_punta = sum(hourly$flujo[punta]) / sum(hourly$propuesta[punta]),
        carga_refuerzo_punta = sum(hourly$flujo[punta]) / sum(hourly$refuerzo[punta]),
        flujo_19 = hourly$flujo[hourly$hora == 19],
        actual_19 = hourly$actual[hourly$hora == 19],
        propuesta_19 = hourly$propuesta[hourly$hora == 19]
      )
    )
  }

  miercoles <- build_day(3, rs_j[3])
  sabado <- build_day(6, 5)

  list(
    ok = TRUE,
    source = "calculado",
    rutas = list(base = ruta_base, horarios = ruta_hor),
    refuerzos_semana_jockey = rs_j,
    miercoles = miercoles,
    sabado = sabado
  )
}

load_tallas_demo_data <- function(root_dir) {
  ruta_stock_d <- find_input_file(root_dir, "Stock y Venta B2C 26-09-2026.xlsx", "^Stock y Venta B2C 26-09-2026.*\\.xlsx$")
  ruta_stock_s <- find_input_file(root_dir, "Stock y Ventas B2C Semana 38 ano 2026.xlsx", "^Stock y Ventas B2C Semana 38.*\\.xlsx$")

  tiene_bases <- file.exists(ruta_stock_d) && file.exists(ruta_stock_s)

  list(
    source = if (tiene_bases) "Bases internas detectadas; demo en caso precalculado del informe." else "Caso precalculado del informe",
    case = list(
      modelo = "3ME10101430-M-WHT",
      talla = "US 9",
      origen_codigo = "TB MACIX",
      origen_nombre = "Mall Aventura Chiclayo",
      destino_codigo = "TB MPTRU",
      destino_nombre = "Mall Plaza Trujillo",
      stock_origen = 3L,
      stock_destino = 0L,
      transferir = 1L
    ),
    reglas = list(
      "Origen: puede ceder el excedente sobre 1 unidad por modelo+talla.",
      "Destino: debe exhibir el modelo y estar en 0 para esa talla.",
      "Prioridad: mayor demanda esperada (w = p * ed) y preferencia de misma region cuando hay alternativas."
    ),
    red = list(
      tiendas = 14L,
      unidades = 1034L,
      cobertura_antes = 73.6,
      cobertura_despues = 84.5
    ),
    validaciones = list(
      cobertura_mptru_antes = 72.1,
      cobertura_mptru_despues = 87.2,
      cobertura_jockey_antes = 76.9,
      cobertura_jockey_despues = 85.8
    )
  )
}
