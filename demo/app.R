suppressPackageStartupMessages({
  library(shiny)
  library(ggplot2)
  library(dplyr)
  library(tidyr)
  library(scales)
})

source("model_utils.R", local = TRUE)

root_dir <- normalizePath("..", winslash = "/", mustWork = TRUE)
turnos_data <- load_turnos_demo_data(root_dir)
tallas_data <- load_tallas_demo_data(root_dir)

fmt_dec <- function(x, digits = 1) format(round(x, digits), nsmall = digits, decimal.mark = ",")

card_metric <- function(label, value, accent = FALSE, subtitle = NULL) {
  cls <- if (accent) "metric-card accent" else "metric-card"
  div(
    class = cls,
    div(class = "metric-label", label),
    div(class = "metric-value", value),
    if (!is.null(subtitle)) div(class = "metric-sub", subtitle)
  )
}

ui <- fluidPage(
  tags$head(
    tags$style(HTML("
      body { background:#f7f8fa; color:#1e1e1e; font-family: 'Segoe UI', sans-serif; }
      .container-fluid { max-width: 1540px; }
      .title-main { font-size: 30px; font-weight: 700; margin: 8px 0 2px 0; }
      .subtitle-main { color: #404040; margin-bottom: 10px; }
      .controls { background: white; border-radius: 12px; padding: 10px 12px; border: 1px solid #dde2ea; margin-bottom: 10px; }
      .metric-grid { display:grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px; margin-bottom: 10px; }
      .metric-card { background:white; border:1px solid #dfe4ec; border-radius: 12px; padding: 10px 12px; min-height: 88px; }
      .metric-card.accent { border:2px solid #2066e8; background:#eef4ff; }
      .metric-label { font-size: 13px; color:#3e4a5a; }
      .metric-value { font-size: 34px; font-weight: 800; line-height: 1.1; color:#0d2f6d; }
      .metric-sub { font-size: 12px; color:#5f6b7a; margin-top: 2px; }
      .panel-block { background:white; border:1px solid #dde2ea; border-radius:12px; padding: 10px 12px; margin-bottom: 10px; }
      .hint { color:#4d5663; font-size: 13px; }
      .big-note { font-size: 20px; font-weight: 700; color:#0d2f6d; }
      .transfer-cards { display:grid; grid-template-columns: 1fr 1fr; gap: 12px; margin: 10px 0; }
      .store-card { background:white; border:1px solid #d9e0ea; border-radius:12px; padding: 12px; }
      .store-card h4 { margin: 0 0 2px 0; font-size: 20px; }
      .store-stock { font-size: 42px; font-weight: 800; color:#0d2f6d; margin: 6px 0; }
      .store-stock small { font-size: 16px; color:#4f5b69; font-weight: 600; }
      details { border:1px dashed #c5ccd8; border-radius: 10px; padding: 6px 10px; margin-top: 8px; }
      summary { cursor:pointer; font-weight: 600; color:#264e8a; }
      .result-banner { background:#eef4ff; border:1px solid #b7cdf6; border-radius:12px; padding: 10px; font-size: 18px; font-weight:700; color:#173b77; }
      .action-row .btn { margin-right: 6px; }
      .tab-content { min-height: calc(100vh - 180px); }
      .small-table td, .small-table th { font-size: 13px; padding: 4px 8px !important; }
      @media (max-width: 1200px) {
        .metric-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
        .transfer-cards { grid-template-columns: 1fr; }
      }
    "))
  ),
  div(class = "title-main", "Demo interactiva · The Box"),
  div(class = "subtitle-main", "Apertura por defecto en Jockey Plaza. Diseñada para sustentación en 90 segundos."),
  tabsetPanel(
    id = "tabs",
    tabPanel(
      "Turnos de asesores",
      if (!isTRUE(turnos_data$ok)) {
        div(
          class = "panel-block",
          h4("No se pudo calcular la demo de turnos"),
          p(turnos_data$reason)
        )
      } else {
        tagList(
          div(
            class = "controls",
            fluidRow(
              column(
                width = 3,
                selectInput("dia", "Escenario", choices = c("Miércoles" = "miercoles", "Sábado" = "sabado"), selected = "miercoles")
              ),
              column(
                width = 4,
                conditionalPanel(
                  condition = "input.dia == 'sabado'",
                  checkboxInput("mostrar_refuerzo_sab", "Mostrar escenario con 5 refuerzos (18:00–22:00)", value = FALSE)
                )
              ),
              column(
                width = 5,
                div(
                  class = "action-row",
                  style = "padding-top: 24px;",
                  actionButton("btn_reorganizar", "Reorganizar turnos", class = "btn-primary"),
                  actionButton("btn_reset_turnos", "Reiniciar ejemplo")
                )
              )
            )
          ),
          uiOutput("metricas_turnos"),
          div(class = "panel-block", plotOutput("plot_turnos", height = "250px")),
          div(class = "panel-block", uiOutput("frase_central")),
          div(class = "panel-block", uiOutput("detalle_turnos")),
          div(
            class = "panel-block",
            tags$details(
              tags$summary("Cómo se calcula"),
              tags$ol(
                tags$li("El modelo elige cantidades enteras de turnos existentes (tipos ya usados por la empresa)."),
                tags$li("Minimiza déficit horario contra 9 visitas/asesor y añade peso 0,1 al déficit contra 7."),
                tags$li("Respeta personas del día, horas-persona presupuestadas y cobertura mínima operativa del script.")
              )
            ),
            div(class = "hint", "Fuente: bloques 21 y 25 de the_box_analisis (5).R.")
          )
        )
      }
    ),
    tabPanel(
      "Disponibilidad de tallas",
      tagList(
        div(
          class = "controls",
          fluidRow(
            column(
              width = 8,
              div(class = "hint", paste("Modo:", tallas_data$source)),
              div(class = "big-note", sprintf("Caso: %s · talla %s", tallas_data$case$modelo, tallas_data$case$talla))
            ),
            column(
              width = 4,
              div(
                class = "action-row",
                style = "padding-top: 20px;",
                actionButton("btn_transferir", "Aplicar transferencia", class = "btn-primary"),
                actionButton("btn_reset_talla", "Reiniciar ejemplo")
              )
            )
          )
        ),
        uiOutput("stock_cards"),
        div(class = "panel-block", tableOutput("tabla_movimiento")),
        div(
          class = "panel-block",
          h4("Por qué este movimiento"),
          tags$ul(lapply(tallas_data$reglas, tags$li)),
          tags$p(class = "hint", "En este caso, el destino con mayor prioridad es Mall Plaza Trujillo y el origen elegido (Mall Aventura Chiclayo) conserva 1+ unidades.")
        ),
        div(
          class = "result-banner",
          textOutput("resumen_red", inline = TRUE)
        ),
        div(
          class = "panel-block",
          tags$details(
            tags$summary("Cobertura por tienda del caso (bloque 26)"),
            tableOutput("tabla_cobertura")
          )
        )
      )
    )
  )
)

server <- function(input, output, session) {
  reorganizado <- reactiveVal(FALSE)
  transferencia_aplicada <- reactiveVal(FALSE)

  observeEvent(input$btn_reorganizar, reorganizado(TRUE))
  observeEvent(input$btn_transferir, transferencia_aplicada(TRUE))

  observeEvent(input$btn_reset_turnos, {
    reorganizado(FALSE)
    updateSelectInput(session, "dia", selected = "miercoles")
    updateCheckboxInput(session, "mostrar_refuerzo_sab", value = FALSE)
  })

  observeEvent(input$btn_reset_talla, transferencia_aplicada(FALSE))

  day_data <- reactive({
    req(turnos_data$ok)
    if (identical(input$dia, "sabado")) turnos_data$sabado else turnos_data$miercoles
  })

  output$metricas_turnos <- renderUI({
    d <- day_data()
    m <- d$metrics
    flujo19 <- round(m$flujo_19, 0)
    carga_actual_19 <- m$flujo_19 / m$actual_19
    carga_propuesta_19 <- m$flujo_19 / m$propuesta_19
    sabado_ref <- identical(input$dia, "sabado") && isTRUE(input$mostrar_refuerzo_sab)

    div(
      class = "metric-grid",
      card_metric("Visitas esperadas a las 19:00", format(flujo19, decimal.mark = ",")),
      card_metric(
        "Asesores a las 19:00",
        paste0(m$actual_19, " → ", m$propuesta_19),
        accent = reorganizado()
      ),
      card_metric(
        "Carga puntual 19:00",
        paste0(fmt_dec(carga_actual_19, 1), " → ", fmt_dec(carga_propuesta_19, 1)),
        subtitle = "visitas / asesor / hora"
      ),
      if (sabado_ref) {
        card_metric(
          "Carga punta con 5 refuerzos",
          fmt_dec(m$carga_refuerzo_punta, 1),
          accent = TRUE
        )
      } else {
        card_metric(
          "Carga promedio franja punta",
          paste0(fmt_dec(m$carga_actual_punta, 1), " → ", fmt_dec(m$carga_propuesta_punta, 1)),
          accent = TRUE
        )
      }
    )
  })

  output$plot_turnos <- renderPlot({
    d <- day_data()
    df <- d$hourly %>%
      dplyr::transmute(
        hora,
        `Plan actual` = actual,
        `Propuesta (misma dotación)` = propuesta,
        `Con refuerzo` = refuerzo
      ) %>%
      tidyr::pivot_longer(-hora, names_to = "escenario", values_to = "asesores")

    if (!(identical(input$dia, "sabado") && isTRUE(input$mostrar_refuerzo_sab))) {
      df <- df %>% dplyr::filter(escenario != "Con refuerzo")
    }

    changed_hours <- d$hourly$hora[d$hourly$actual != d$hourly$propuesta]
    labs_changed <- if (reorganizado()) data.frame(hora = changed_hours) else data.frame(hora = numeric(0))

    ggplot(df, aes(x = factor(hora), y = asesores, fill = escenario)) +
      annotate("rect", xmin = which(levels(factor(df$hora)) == "19") - 0.6, xmax = which(levels(factor(df$hora)) == "19") + 0.6, ymin = -Inf, ymax = Inf, alpha = 0.08, fill = "#f39c12") +
      geom_col(position = position_dodge(width = 0.75), width = 0.68, color = "white") +
      geom_text(
        data = labs_changed,
        aes(x = factor(hora), y = max(df$asesores) + 0.3, label = "cambia"),
        inherit.aes = FALSE,
        color = "#c0392b",
        fontface = "bold",
        size = 3.5
      ) +
      scale_fill_manual(values = c(
        "Plan actual" = "#8ea0b8",
        "Propuesta (misma dotación)" = "#2066e8",
        "Con refuerzo" = "#18a999"
      )) +
      labs(
        x = "Hora",
        y = "Asesores programados",
        fill = NULL,
        title = if (identical(input$dia, "miercoles")) "Jockey Plaza · Miércoles" else "Jockey Plaza · Sábado",
        subtitle = "Barras agrupadas con escala común. La franja de las 19:00 está resaltada."
      ) +
      theme_minimal(base_size = 12) +
      theme(
        legend.position = "top",
        plot.title = element_text(face = "bold"),
        panel.grid.minor = element_blank()
      ) +
      coord_cartesian(ylim = c(0, max(df$asesores) + 1.2))
  })

  output$frase_central <- renderUI({
    d <- day_data()
    m <- d$metrics

    if (identical(input$dia, "miercoles")) {
      div(
        tags$p(
          class = "big-note",
          sprintf(
            "A las 19:00 esperamos %s visitas. El horario actual deja %d asesores; al mover entradas/salidas coinciden %d, con las mismas %d personas y %d horas-persona en el día.",
            format(round(m$flujo_19, 0), decimal.mark = ","),
            m$actual_19,
            m$propuesta_19,
            d$personas,
            m$horas_actual
          )
        ),
        tags$p(
          class = "hint",
          sprintf(
            "Puntual 19:00: %s/%d = %s y %s/%d = %s. Promedio franja punta: %s → %s visitas por persona y hora.",
            format(round(m$flujo_19, 0), decimal.mark = ","),
            m$actual_19,
            fmt_dec(m$flujo_19 / m$actual_19, 1),
            format(round(m$flujo_19, 0), decimal.mark = ","),
            m$propuesta_19,
            fmt_dec(m$flujo_19 / m$propuesta_19, 1),
            fmt_dec(m$carga_actual_punta, 1),
            fmt_dec(m$carga_propuesta_punta, 1)
          )
        )
      )
    } else {
      div(
        tags$p(
          class = "big-note",
          sprintf(
            "Sábado: con %d asesores de apertura a cierre, reorganizar no cambia la carga punta (%s).",
            d$personas,
            fmt_dec(m$carga_propuesta_punta, 1)
          )
        ),
        tags$p(
          class = "hint",
          sprintf(
            "Con 5 refuerzos de 18:00 a 22:00, la carga punta baja de %s a %s. Aquí sí se añaden horas (de %d a %d).",
            fmt_dec(m$carga_actual_punta, 1),
            fmt_dec(m$carga_refuerzo_punta, 1),
            m$horas_actual,
            m$horas_actual + 20
          )
        )
      )
    }
  })

  output$detalle_turnos <- renderUI({
    d <- day_data()
    shifts_same <- d$shift_counts_same[d$shift_counts_same > 0]
    shifts_ref <- d$shift_counts_ref[d$shift_counts_ref > 0]

    tags$details(
      tags$summary(if (identical(input$dia, "miercoles")) "Detalle de turnos de las cinco personas" else "Detalle de turnos del equipo del sábado"),
      tags$p(class = "hint", "Plan actual reconstruido compatible con la dotación por hora del archivo de horarios."),
      tableOutput("tabla_detalle_personas"),
      tags$hr(),
      tags$strong("Turnos propuestos (misma dotación): "),
      tags$span(paste(paste(names(shifts_same), shifts_same, sep = " x"), collapse = " · ")),
      tags$br(),
      tags$strong("Turnos con refuerzo del ejemplo: "),
      tags$span(paste(paste(names(shifts_ref), shifts_ref, sep = " x"), collapse = " · "))
    )
  })

  output$tabla_detalle_personas <- renderTable({
    day_data()$shift_detail
  }, striped = TRUE, bordered = TRUE, spacing = "xs")

  output$stock_cards <- renderUI({
    cs <- tallas_data$case
    aplicado <- transferencia_aplicada()
    origen_after <- cs$stock_origen - if (aplicado) cs$transferir else 0L
    destino_after <- cs$stock_destino + if (aplicado) cs$transferir else 0L

    div(
      class = "transfer-cards",
      div(
        class = "store-card",
        h4(cs$origen_nombre),
        div(class = "hint", paste("Código:", cs$origen_codigo)),
        div(class = "store-stock", HTML(paste0(origen_after, " <small>pares</small>"))),
        div(class = "hint", paste("Antes:", cs$stock_origen, "· Después:", origen_after))
      ),
      div(
        class = "store-card",
        h4(cs$destino_nombre),
        div(class = "hint", paste("Código:", cs$destino_codigo)),
        div(class = "store-stock", HTML(paste0(destino_after, " <small>pares</small>"))),
        div(class = "hint", paste("Antes:", cs$stock_destino, "· Después:", destino_after))
      )
    )
  })

  output$tabla_movimiento <- renderTable({
    cs <- tallas_data$case
    aplicado <- transferencia_aplicada()
    data.frame(
      paso = c("Estado inicial", "Aplicar transferencia"),
      origen = c(cs$stock_origen, if (aplicado) cs$stock_origen - cs$transferir else cs$stock_origen),
      destino = c(cs$stock_destino, if (aplicado) cs$stock_destino + cs$transferir else cs$stock_destino),
      detalle = c(
        "Mall Aventura Chiclayo tiene excedente y Mall Plaza Trujillo está en 0.",
        if (aplicado) "Se mueve 1 par: Chiclayo 3→2, Trujillo 0→1." else "Pulse “Aplicar transferencia” para ejecutar el movimiento."
      ),
      stringsAsFactors = FALSE
    )
  }, striped = TRUE, bordered = TRUE, spacing = "xs")

  output$resumen_red <- renderText({
    r <- tallas_data$red
    sprintf(
      "Resultado potencial de toda la redistribución (corte 20/09/2026): %d tiendas, %s pares por transferir y cobertura ponderada de demanda de %s%% a %s%%.",
      r$tiendas,
      format(r$unidades, big.mark = ".", decimal.mark = ","),
      fmt_dec(r$cobertura_antes, 1),
      fmt_dec(r$cobertura_despues, 1)
    )
  })

  output$tabla_cobertura <- renderTable({
    v <- tallas_data$validaciones
    data.frame(
      tienda = c("Mall Plaza Trujillo", "Jockey Plaza"),
      antes = c(v$cobertura_mptru_antes, v$cobertura_jockey_antes),
      despues = c(v$cobertura_mptru_despues, v$cobertura_jockey_despues),
      stringsAsFactors = FALSE
    )
  }, striped = TRUE, bordered = TRUE, spacing = "xs")
}

shinyApp(ui = ui, server = server)
