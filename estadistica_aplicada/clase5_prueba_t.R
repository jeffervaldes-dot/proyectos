###############################################################
# Estadística Aplicada - Clase 5
# Prueba t para 2 muestras: pareadas e independientes
#
# Versión robusta: valida paquetes, archivos, columnas y datos
# antes de cada prueba, para que el script no se detenga con
# errores. Si algo falla, muestra un mensaje claro y sigue.
###############################################################


###############################################################
### 0. Configuración
###############################################################

# Carpeta donde están los archivos de la clase (ajustar según el equipo)
ruta_clase <- "C:/Users/jvaldes/OneDrive - Tecnoquimicas/JVB-U/Estadistica Aplicada (Presencial)/Clase 5"

archivo_pareadas      <- "datos_long.xlsx"    # columnas: Voluntario, Prueba, Valor
archivo_independientes <- "llenado_long.xlsx" # columnas: Voluntario (grupo A/B), Valor

# Nivel de significancia
alpha <- 0.05


###############################################################
### 0.1 Paquetes (se instalan solo si faltan)
###############################################################

paquetes <- c("readxl", "dplyr", "tidyr")
faltantes <- paquetes[!vapply(paquetes, requireNamespace, logical(1), quietly = TRUE)]
if (length(faltantes) > 0) {
  cat("Instalando paquetes faltantes:", paste(faltantes, collapse = ", "), "\n")
  install.packages(faltantes)
}
suppressPackageStartupMessages({
  library(readxl)
  library(dplyr)
  library(tidyr)
})


###############################################################
### 0.2 Funciones auxiliares
###############################################################

# Ejecuta un bloque y, si hay error, lo muestra sin detener el script
seguro <- function(expr, contexto) {
  tryCatch(
    expr,
    error = function(e) {
      cat("\n[AVISO] No se pudo completar:", contexto, "\n  Motivo:", conditionMessage(e), "\n")
      NULL
    }
  )
}

# Lee un Excel verificando que exista; en RStudio permite escogerlo a mano
leer_excel_seguro <- function(carpeta, archivo) {
  ruta <- file.path(carpeta, archivo)
  if (!file.exists(ruta)) {
    cat("\n[AVISO] No se encontró el archivo:\n ", ruta, "\n")
    if (interactive()) {
      cat("  Seleccione el archivo manualmente en la ventana que se abre...\n")
      ruta <- tryCatch(file.choose(), error = function(e) NA_character_)
    } else {
      ruta <- NA_character_
    }
    if (is.na(ruta) || !file.exists(ruta)) {
      stop("archivo '", archivo, "' no disponible. Revise 'ruta_clase'.")
    }
  }
  datos <- as.data.frame(read_excel(ruta))
  names(datos) <- trimws(names(datos))
  if (nrow(datos) == 0) stop("el archivo '", basename(ruta), "' no tiene filas.")
  datos
}

# Busca una columna sin importar mayúsculas/minúsculas ni espacios
buscar_columna <- function(datos, candidatos) {
  nombres <- tolower(trimws(names(datos)))
  for (c in tolower(candidatos)) {
    i <- which(nombres == c)
    if (length(i) > 0) return(names(datos)[i[1]])
  }
  NA_character_
}

# Convierte a número aceptando coma decimal ("12,5" -> 12.5)
a_numero <- function(x) {
  if (is.numeric(x)) return(x)
  x <- gsub(",", ".", trimws(as.character(x)), fixed = TRUE)
  suppressWarnings(as.numeric(x))
}

# Limpia etiquetas de grupo: texto, sin espacios, en mayúscula
a_etiqueta <- function(x) toupper(trimws(as.character(x)))

# Elige las dos etiquetas a comparar (A y B si existen)
elegir_niveles <- function(g) {
  niveles <- sort(unique(g[!is.na(g) & g != ""]))
  if (all(c("A", "B") %in% niveles)) return(c("A", "B"))
  if (length(niveles) < 2) {
    stop("se necesitan 2 grupos y solo se encontró: ",
         if (length(niveles) == 0) "(ninguno)" else paste(niveles, collapse = ", "))
  }
  if (length(niveles) > 2) {
    cat("[AVISO] Hay más de 2 grupos (", paste(niveles, collapse = ", "),
        "). Se comparan los dos primeros.\n")
  }
  niveles[1:2]
}

# Shapiro-Wilk solo cuando es aplicable (3 a 5000 datos y no constantes)
normalidad_segura <- function(x, nombre) {
  x <- x[is.finite(x)]
  if (length(x) < 3 || length(x) > 5000) {
    cat("Shapiro-Wilk (", nombre, "): no aplica, n =", length(x), "(requiere 3 a 5000)\n")
    return(invisible(NULL))
  }
  if (length(unique(x)) == 1) {
    cat("Shapiro-Wilk (", nombre, "): no aplica, todos los valores son iguales\n")
    return(invisible(NULL))
  }
  sw <- shapiro.test(x)
  cat("Shapiro-Wilk (", nombre, "): W =", round(sw$statistic, 4),
      ", p =", format.pval(sw$p.value, digits = 4),
      if (sw$p.value > alpha) "→ compatible con normalidad\n" else "→ NO normal (interpretar con cautela)\n")
  invisible(sw)
}

# Mensaje de decisión estándar
interpretar <- function(p, etiqueta, texto_h1) {
  if (is.na(p)) {
    cat(etiqueta, ": p-valor no disponible\n")
  } else if (p < alpha) {
    cat(etiqueta, ": p =", format.pval(p, digits = 4), "< alpha → se rechaza H0:", texto_h1, "\n")
  } else {
    cat(etiqueta, ": p =", format.pval(p, digits = 4), ">= alpha → no se rechaza H0: no hay evidencia suficiente\n")
  }
}


###############################################################
### 1. Prueba t para 2 muestras pareadas (relacionadas)
###############################################################

resultado_pareado <- seguro({
  cat("\n=========== PRUEBA T PAREADA ===========\n")

  datos <- leer_excel_seguro(ruta_clase, archivo_pareadas)
  str(datos)

  col_id    <- buscar_columna(datos, c("Voluntario", "Sujeto", "ID"))
  col_grupo <- buscar_columna(datos, c("Prueba", "Tratamiento", "Grupo"))
  col_valor <- buscar_columna(datos, c("Valor", "Respuesta"))
  if (anyNA(c(col_id, col_grupo, col_valor))) {
    stop("faltan columnas. Se esperaban Voluntario, Prueba y Valor; el archivo tiene: ",
         paste(names(datos), collapse = ", "))
  }

  datos <- data.frame(
    Voluntario = trimws(as.character(datos[[col_id]])),
    Prueba     = a_etiqueta(datos[[col_grupo]]),
    Valor      = a_numero(datos[[col_valor]]),
    stringsAsFactors = FALSE
  )
  niveles <- elegir_niveles(datos$Prueba)
  datos <- datos %>% filter(Prueba %in% niveles, !is.na(Voluntario), Voluntario != "")

  n_no_num <- sum(is.na(datos$Valor))
  if (n_no_num > 0) cat("[AVISO]", n_no_num, "valor(es) vacíos o no numéricos se ignoran.\n")

  # Si un voluntario tiene la misma prueba repetida, se promedia
  repetidos <- datos %>% count(Voluntario, Prueba) %>% filter(n > 1)
  if (nrow(repetidos) > 0) {
    cat("[AVISO] Voluntarios con mediciones repetidas (se promedian):",
        paste(unique(repetidos$Voluntario), collapse = ", "), "\n")
  }

  # Formato wide: una fila por voluntario, columnas A y B
  datos_wide <- datos %>%
    filter(!is.na(Valor)) %>%
    group_by(Voluntario, Prueba) %>%
    summarise(Valor = mean(Valor), .groups = "drop") %>%
    pivot_wider(names_from = Prueba, values_from = Valor)

  for (nv in niveles) if (!nv %in% names(datos_wide)) datos_wide[[nv]] <- NA_real_

  incompletos <- datos_wide$Voluntario[is.na(datos_wide[[niveles[1]]]) | is.na(datos_wide[[niveles[2]]])]
  if (length(incompletos) > 0) {
    cat("[AVISO] Voluntarios sin par completo (se excluyen):", paste(incompletos, collapse = ", "), "\n")
  }
  datos_wide <- datos_wide[!datos_wide$Voluntario %in% incompletos, ]
  print(as.data.frame(datos_wide))

  a <- datos_wide[[niveles[1]]]
  b <- datos_wide[[niveles[2]]]
  diferencias <- a - b

  if (length(diferencias) < 2) {
    stop("se necesitan al menos 2 pares completos; hay ", length(diferencias), ".")
  }

  # Supuesto: las DIFERENCIAS deben ser aproximadamente normales
  normalidad_segura(diferencias, paste(niveles, collapse = " - "))

  if (sd(diferencias) == 0) {
    cat("Todas las diferencias son iguales (", diferencias[1],
        "): la prueba t no se puede calcular (varianza cero).\n")
    NULL
  } else {
    prueba_t <- t.test(a, b, paired = TRUE, conf.level = 1 - alpha)
    print(prueba_t)
    interpretar(prueba_t$p.value, "Pareada",
                paste("hay diferencia significativa entre", niveles[1], "y", niveles[2]))
    prueba_t
  }
}, "prueba t pareada")


###############################################################
### 2. Prueba t para 2 muestras independientes
###############################################################

resultado_independiente <- seguro({
  cat("\n=========== PRUEBA T INDEPENDIENTE ===========\n")

  datos <- leer_excel_seguro(ruta_clase, archivo_independientes)
  str(datos)

  col_grupo <- buscar_columna(datos, c("Voluntario", "Grupo", "Prueba", "Maquina", "Tratamiento"))
  col_valor <- buscar_columna(datos, c("Valor", "Respuesta"))
  if (anyNA(c(col_grupo, col_valor))) {
    stop("faltan columnas. Se esperaban Voluntario (o Grupo) y Valor; el archivo tiene: ",
         paste(names(datos), collapse = ", "))
  }

  grupo <- a_etiqueta(datos[[col_grupo]])
  valor <- a_numero(datos[[col_valor]])
  niveles <- elegir_niveles(grupo)

  n_no_num <- sum(is.na(valor) & grupo %in% niveles)
  if (n_no_num > 0) cat("[AVISO]", n_no_num, "valor(es) vacíos o no numéricos se ignoran.\n")

  # Separar grupos (sin NA)
  x1 <- valor[grupo == niveles[1] & is.finite(valor)]
  x2 <- valor[grupo == niveles[2] & is.finite(valor)]
  cat("Grupo", niveles[1], ": n =", length(x1), "| Grupo", niveles[2], ": n =", length(x2), "\n")

  if (length(x1) < 2 || length(x2) < 2) {
    stop("cada grupo necesita al menos 2 datos.")
  }
  if (var(x1) == 0 && var(x2) == 0) {
    stop("ambos grupos tienen varianza cero; la prueba t no se puede calcular.")
  }

  # Supuesto de normalidad en cada grupo
  normalidad_segura(x1, paste("grupo", niveles[1]))
  normalidad_segura(x2, paste("grupo", niveles[2]))

  # Prueba de igualdad de varianzas (F de Fisher)
  if (var(x1) > 0 && var(x2) > 0) {
    prueba_var <- var.test(x1, x2)
    print(prueba_var)
    varianzas_iguales <- prueba_var$p.value > alpha
  } else {
    cat("Un grupo tiene varianza cero: no se aplica var.test, se asumen varianzas diferentes.\n")
    varianzas_iguales <- FALSE
  }

  if (varianzas_iguales) {
    cat("Varianzas iguales → usando var.equal = TRUE (t de Student)\n")
  } else {
    cat("Varianzas diferentes → usando var.equal = FALSE (t de Welch)\n")
  }

  resultado <- t.test(x1, x2,
                      var.equal = varianzas_iguales,
                      alternative = "two.sided",
                      mu = 0,
                      conf.level = 1 - alpha)
  print(resultado)
  interpretar(resultado$p.value, "Independientes",
              paste("las medias de", niveles[1], "y", niveles[2], "son diferentes"))
  resultado
}, "prueba t para muestras independientes")

cat("\nFin del script.\n")
